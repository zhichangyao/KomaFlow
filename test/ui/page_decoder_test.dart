import 'package:flutter_test/flutter_test.dart';
import 'package:image_viewer/core/image/image_header.dart';
import 'package:image_viewer/ui/page_decoder.dart';
import 'package:image_viewer/ui/page_image.dart';

const _all = {
  '.jpg',
  '.jpeg',
  '.png',
  '.heic',
  '.heif',
  '.avif',
  '.jxl',
  '.tiff',
  '.webp',
  '.gif',
  '.bmp',
};
const _window = DecodeTarget(1600, 1200); // 800x600 window at 2x

DecoderBackend choose(
  String name, {
  int? w,
  int? h,
  int orientation = 1,
  Set<String> imageio = _all,
  DecodeTarget target = _window,
}) => chooseBackend(
  name: name,
  imageioExtensions: imageio,
  target: target,
  header: w == null ? null : (size: ImageSize(w, h!), orientation: orientation),
);

void main() {
  group('chooseBackend (measured rule, docs/performance.md)', () {
    test('typical manga JPEG: Flutter (libjpeg-turbo 5/8 scaling wins)', () {
      expect(choose('p1.jpg', w: 1400, h: 2000), DecoderBackend.flutter);
      expect(choose('scan.jpg', w: 1600, h: 2300), DecoderBackend.flutter);
    });

    test('JPEG at least twice the target: ImageIO (DCT subsampling)', () {
      expect(choose('big.jpg', w: 4000, h: 5600), DecoderBackend.imageio);
      expect(choose('photo.JPEG', w: 2000, h: 2800), DecoderBackend.imageio);
    });

    test('EXIF-rotated or headerless JPEG: Flutter', () {
      expect(
        choose('big.jpg', w: 4000, h: 5600, orientation: 6),
        DecoderBackend.flutter,
      );
      expect(choose('big.jpg'), DecoderBackend.flutter);
    });

    test('small JPEG that is not downscaled at all: Flutter', () {
      expect(choose('tiny.jpg', w: 300, h: 200), DecoderBackend.flutter);
    });

    test('webtoon: width-only target', () {
      const strip = DecodeTarget.width(400);
      expect(
        choose('s.jpg', w: 800, h: 4000, target: strip),
        DecoderBackend.imageio,
      );
      expect(
        choose('s.jpg', w: 700, h: 4000, target: strip),
        DecoderBackend.flutter,
      );
    });

    test('PNG, HEIC, AVIF, JXL, TIFF: ImageIO', () {
      for (final n in [
        'a.png',
        'a.heic',
        'a.HEIF',
        'a.avif',
        'a.jxl',
        'a.tiff',
      ]) {
        expect(choose(n), DecoderBackend.imageio, reason: n);
      }
    });

    test('WebP, GIF, BMP: Flutter', () {
      for (final n in ['a.webp', 'a.gif', 'a.bmp']) {
        expect(choose(n), DecoderBackend.flutter, reason: n);
      }
    });

    test('without the plugin everything goes to Flutter', () {
      for (final n in ['a.png', 'a.heic', 'a.jpg']) {
        expect(
          choose(n, w: 4000, h: 5600, imageio: const {}),
          DecoderBackend.flutter,
        );
      }
    });
  });
}
