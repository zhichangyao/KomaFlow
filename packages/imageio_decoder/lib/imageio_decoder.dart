/// Image decoding through Apple's ImageIO on macOS and iOS.
///
/// Decodes at a target size (downsampling while decoding), applies EXIF
/// orientation and colour management, and supports every format the OS can
/// read: besides JPEG / PNG / GIF / WebP this includes HEIC, AVIF (macOS 13 /
/// iOS 16) and JPEG XL (macOS 14 / iOS 17).
library;

import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A decoded image plus the size of the original (orientation applied).
class ImageioImage {
  ImageioImage(
    this.image,
    this.sourceWidth,
    this.sourceHeight, {
    this.nativeDecodeMs = 0,
    this.nativeDrawMs = 0,
  });

  /// Time ImageIO spent decoding, and converting to RGBA (profiling only).
  final double nativeDecodeMs;
  final double nativeDrawMs;

  /// Owned by the caller; call [ui.Image.dispose] when done.
  final ui.Image image;
  final int sourceWidth;
  final int sourceHeight;
}

/// Thrown when ImageIO cannot decode the data (or the plugin is missing).
class ImageioDecodeException implements Exception {
  ImageioDecodeException(this.message);

  final String message;

  @override
  String toString() => 'ImageioDecodeException: $message';
}

abstract final class ImageioDecoder {
  static const _channel = MethodChannel('imageio_decoder');

  /// Whether this platform has the plugin at all.
  static bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isMacOS || Platform.isIOS);

  static Set<String>? _extensions;

  /// File extensions (lowercase, without the dot) that this OS can decode.
  /// Empty on other platforms or if the plugin is unavailable.
  static Future<Set<String>> supportedExtensions() async {
    if (_extensions != null) return _extensions!;
    if (!isSupportedPlatform) return _extensions = const {};
    try {
      final list = await _channel.invokeListMethod<String>(
        'supportedExtensions',
      );
      return _extensions = {...?list};
    } on MissingPluginException {
      return _extensions = const {};
    }
  }

  /// Decodes [bytes] (or the file at [path]) so that it fits into
  /// [maxWidth] × [maxHeight] physical pixels ([maxHeight] null: fit the
  /// width only). Never upscales.
  static Future<ImageioImage> decode({
    Uint8List? bytes,
    String? path,
    required int maxWidth,
    int? maxHeight,
  }) async {
    assert(
      (bytes == null) != (path == null),
      'give exactly one of bytes / path',
    );
    final Map<Object?, Object?>? reply;
    try {
      reply = await _channel.invokeMapMethod<Object?, Object?>('decode', {
        'bytes': ?bytes,
        'path': ?path,
        'maxWidth': maxWidth,
        'maxHeight': ?maxHeight,
      });
    } on PlatformException catch (e) {
      throw ImageioDecodeException(e.message ?? e.code);
    } on MissingPluginException {
      throw ImageioDecodeException('plugin not available on this platform');
    }
    if (reply == null) throw ImageioDecodeException('empty reply');

    final width = reply['width']! as int;
    final height = reply['height']! as int;
    final pixels = reply['pixels']! as Uint8List;
    final image = await _imageFromPixels(pixels, width, height);
    return ImageioImage(
      image,
      reply['sourceWidth']! as int,
      reply['sourceHeight']! as int,
      nativeDecodeMs: (reply['decodeMs'] as num?)?.toDouble() ?? 0,
      nativeDrawMs: (reply['drawMs'] as num?)?.toDouble() ?? 0,
    );
  }

  static Future<ui.Image> _imageFromPixels(
    Uint8List pixels,
    int width,
    int height,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    ui.Codec? codec;
    try {
      codec = await descriptor.instantiateCodec();
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      // As in decodePage: keep everything alive until the frame is out.
      codec?.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }
}
