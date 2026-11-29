import 'dart:typed_data';

import 'package:imageio_decoder/imageio_decoder.dart';

import '../core/book/image_formats.dart';
import '../core/image/image_header.dart';
import 'page_image.dart';

enum DecoderBackend {
  /// Flutter's built-in codecs (Skia / Impeller).
  flutter,

  /// Apple's ImageIO through the imageio_decoder plugin (macOS / iOS).
  imageio,
}

/// Formats where ImageIO (through the plugin) measured faster than Flutter's
/// decoder whatever the size (docs/performance.md, "解码器对比").
const _imageioFaster = {
  '.png',
  '.heic',
  '.heif',
  '.avif',
  '.jxl',
  '.tif',
  '.tiff',
};

const _jpeg = {'.jpg', '.jpeg', '.jfif'};

/// Which decoder to use, from measurements on macOS (docs/performance.md):
///
/// * Formats ImageIO cannot read here: Flutter.
/// * PNG, HEIC/HEIF, AVIF, JPEG XL, TIFF: ImageIO (faster, or Flutter cannot
///   read them at all on some OS versions).
/// * JPEG: ImageIO only when it can DCT-subsample by at least 2 (source at
///   least twice the target in both directions) and the image is not EXIF
///   rotated; there it is ~2x faster. Typical manga pages are smaller than
///   that, and Flutter's libjpeg-turbo, which can scale by 5/8 while
///   decoding, is 2-3x faster for them.
/// * WebP, GIF, BMP: Flutter.
DecoderBackend chooseBackend({
  required String name,
  required Set<String> imageioExtensions,
  required DecodeTarget target,
  ImageHeader? header,
}) {
  final ext = imageExtensionOf(name);
  if (!imageioExtensions.contains(ext)) return DecoderBackend.flutter;
  if (!flutterImageExtensions.contains(ext) || _imageioFaster.contains(ext)) {
    return DecoderBackend.imageio;
  }
  if (_jpeg.contains(ext) && header != null && header.orientation == 1) {
    final w = header.size.width, h = header.size.height;
    var scale = target.maxWidth / w;
    if (target.maxHeight != null) {
      final s = target.maxHeight! / h;
      if (s < scale) scale = s;
    }
    if (scale < 1) {
      final needW = (w * scale).round(), needH = (h * scale).round();
      // Same test as the plugin's subsample fast path.
      if (w ~/ 2 >= needW && h ~/ 2 >= needH) return DecoderBackend.imageio;
    }
  }
  return DecoderBackend.flutter;
}

/// Decodes pages at display size with the faster decoder per page (see
/// [chooseBackend]), falling back to Flutter's decoder when ImageIO fails on
/// a format Flutter can read. Folder pages in ImageIO formats are read by
/// path, so their bytes never pass through Dart.
class PageDecoder {
  PageDecoder({required Set<String> imageioExtensions})
    : imageioExtensions = {
        for (final e in imageioExtensions) '.${e.toLowerCase()}',
      };

  /// Flutter's decoder only (other platforms, tests).
  PageDecoder.flutterOnly() : imageioExtensions = const {};

  /// Asks the plugin what this OS can decode.
  static Future<PageDecoder> create() async => PageDecoder(
    imageioExtensions: await ImageioDecoder.supportedExtensions(),
  );

  /// Extensions ImageIO reads on this device, with the dot (`.heic`).
  final Set<String> imageioExtensions;

  bool get hasImageio => imageioExtensions.isNotEmpty;

  /// How many pages each decoder produced (debug checks).
  int imageioDecodes = 0;
  int flutterDecodes = 0;

  /// Decodes page [name] for [target]. [readBytes] loads the encoded data;
  /// [filePath], when given, lets ImageIO read the file itself. [onSize]
  /// receives the original size as early as it is known. [force] overrides
  /// the choice (benchmarks).
  Future<PageImage> decode({
    required String name,
    required Future<Uint8List> Function() readBytes,
    required DecodeTarget target,
    String? filePath,
    void Function(ImageSize size)? onSize,
    DecoderBackend? force,
  }) async {
    final ext = imageExtensionOf(name);
    Uint8List? bytes;
    ImageHeader? header;

    // JPEG needs its header to choose; everything else can decide by name
    // (and ImageIO formats from folders then never load bytes into Dart).
    final needsHeader =
        force == null && _jpeg.contains(ext) && imageioExtensions.contains(ext);
    if (needsHeader || filePath == null) {
      bytes = await readBytes();
      header = readImageHeader(bytes);
      if (header != null) onSize?.call(header.size);
    }

    final backend =
        force ??
        chooseBackend(
          name: name,
          imageioExtensions: imageioExtensions,
          target: target,
          header: header,
        );

    if (backend == DecoderBackend.imageio) {
      try {
        final result = bytes != null
            ? await ImageioDecoder.decode(
                bytes: bytes,
                maxWidth: target.maxWidth,
                maxHeight: target.maxHeight,
              )
            : await ImageioDecoder.decode(
                path: filePath,
                maxWidth: target.maxWidth,
                maxHeight: target.maxHeight,
              );
        final size = ImageSize(result.sourceWidth, result.sourceHeight);
        onSize?.call(size);
        imageioDecodes++;
        return PageImage(result.image, size);
      } on ImageioDecodeException {
        if (!flutterImageExtensions.contains(ext)) rethrow;
        // A format Flutter knows too: try its decoder before giving up.
      }
    }

    if (bytes == null) {
      bytes = await readBytes();
      header = readImageHeader(bytes);
      if (header != null) onSize?.call(header.size);
    }
    final page = await decodePage(bytes, target);
    onSize?.call(page.sourceSize);
    flutterDecodes++;
    return page;
  }
}
