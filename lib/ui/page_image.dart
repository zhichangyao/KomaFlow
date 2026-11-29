import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../core/image/image_header.dart';

/// A decoded page, owned by the reader: [dispose] frees the GPU/CPU memory
/// as soon as the page leaves the preload window.
class PageImage {
  PageImage(this.image, this.sourceSize);

  final ui.Image image;

  /// Size of the original image (EXIF rotation applied). Used for layout;
  /// [image] itself is usually smaller (decoded at display size).
  final ImageSize sourceSize;

  double get aspectRatio => sourceSize.aspectRatio;

  /// Approximate memory use of the decoded bitmap (RGBA).
  int get byteSize => image.width * image.height * 4;

  void dispose() => image.dispose();
}

/// The largest box, in physical pixels, a page will be drawn into.
class DecodeTarget {
  const DecodeTarget(this.maxWidth, this.maxHeight);

  /// Webtoon: fit the width only.
  const DecodeTarget.width(this.maxWidth) : maxHeight = null;

  final int maxWidth;
  final int? maxHeight;

  /// Roughly the same target (within 10 %): not worth re-decoding.
  bool closeTo(DecodeTarget other) {
    bool near(int? a, int? b) =>
        a == null || b == null ? a == b : (a - b).abs() <= math.max(a, b) * 0.1;
    return near(maxWidth, other.maxWidth) && near(maxHeight, other.maxHeight);
  }

  @override
  String toString() => 'DecodeTarget($maxWidth x ${maxHeight ?? '∞'})';
}

/// Longest side we ever decode to; larger textures fail on some GPUs.
const _maxTextureSide = 16384;

/// Decodes [bytes] at display size, never larger than the original.
///
/// This is what `ResizeImage` / `cacheWidth` do under the hood
/// (`instantiateImageCodecWithSize` with a target size), but without going
/// through Flutter's global `ImageCache`, which would keep released pages
/// alive. Animated images show their first frame for now.
Future<PageImage> decodePage(Uint8List bytes, DecodeTarget target) async {
  final header = readImageSize(bytes);
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    var scale = target.maxWidth / w;
    if (target.maxHeight != null) {
      scale = math.min(scale, target.maxHeight! / h);
    }
    scale = math.min(scale, _maxTextureSide / math.max(w, h));
    codec = scale >= 1
        ? await descriptor
              .instantiateCodec() // never upscale
        : await descriptor.instantiateCodec(
            targetWidth: math.max(1, (w * scale).round()),
            targetHeight: math.max(1, (h * scale).round()),
          );
    // The codec decodes lazily from the descriptor's data, so everything
    // must stay alive until the frame is out (disposing earlier crashes the
    // engine's decoder thread).
    final frame = await codec.getNextFrame();
    final image = frame.image;
    return PageImage(image, header ?? ImageSize(image.width, image.height));
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
