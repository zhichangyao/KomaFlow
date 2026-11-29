import 'dart:typed_data';

/// Pixel size of an image as it will be displayed (EXIF rotation applied).
class ImageSize {
  const ImageSize(this.width, this.height);

  final int width;
  final int height;

  /// "Wide" as in NeeView (spec §3.1): width > height × [ratio], default 1.0.
  bool isWide([double ratio = 1.0]) => width > height * ratio;

  double get aspectRatio => width / height;

  @override
  bool operator ==(Object other) =>
      other is ImageSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

/// Size plus the EXIF orientation tag (1 = upright; for 5-8 the width and
/// height in [size] are already swapped to how the image is displayed).
typedef ImageHeader = ({ImageSize size, int orientation});

/// Reads the image size from the first bytes of an encoded image without
/// decoding it. Supports JPEG (incl. EXIF orientation), PNG, GIF, WebP and
/// BMP. Returns `null` for unknown or truncated data.
ImageSize? readImageSize(Uint8List bytes) => readImageHeader(bytes)?.size;

/// Like [readImageSize], also returning the JPEG EXIF orientation (always 1
/// for other formats).
ImageHeader? readImageHeader(Uint8List bytes) {
  ImageHeader? upright(ImageSize? size) =>
      size == null ? null : (size: size, orientation: 1);
  try {
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return upright(_png(bytes));
    }
    if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return _jpeg(bytes);
    }
    if (bytes.length >= 10 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return upright(_positive(_u16le(bytes, 6), _u16le(bytes, 8)));
    }
    if (bytes.length >= 30 &&
        _ascii(bytes, 0, 'RIFF') &&
        _ascii(bytes, 8, 'WEBP')) {
      return upright(_webp(bytes));
    }
    if (bytes.length >= 26 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      final d = ByteData.sublistView(bytes);
      return upright(
        _positive(
          d.getInt32(18, Endian.little).abs(),
          d.getInt32(22, Endian.little).abs(),
        ),
      );
    }
  } on RangeError {
    return null; // truncated header
  }
  return null;
}

ImageSize? _png(Uint8List b) {
  final d = ByteData.sublistView(b);
  return _positive(d.getUint32(16), d.getUint32(20));
}

ImageHeader? _jpeg(Uint8List b) {
  final d = ByteData.sublistView(b);
  var orientation = 1;
  var i = 2;
  while (i + 4 <= b.length) {
    if (b[i] != 0xFF) return null;
    final marker = b[i + 1];
    if (marker == 0xFF) {
      i++; // fill byte
      continue;
    }
    if (marker == 0xD8 ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2; // markers without a length
      continue;
    }
    final length = d.getUint16(i + 2);
    if (length < 2) return null;
    final segment = i + 4;

    if (marker == 0xE1 && orientation == 1) {
      orientation = _exifOrientation(b, segment, length - 2) ?? 1;
    }
    // SOF0..SOF15 except DHT (C4), JPG (C8), DAC (CC).
    if (marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC) {
      final height = d.getUint16(segment + 1);
      final width = d.getUint16(segment + 3);
      // Orientations 5-8 rotate by 90°: width and height swap on screen.
      final size = orientation >= 5 && orientation <= 8
          ? _positive(height, width)
          : _positive(width, height);
      return size == null ? null : (size: size, orientation: orientation);
    }
    if (marker == 0xDA) return null; // start of scan before any SOF
    i += 2 + length;
  }
  return null;
}

/// Orientation tag (0x0112) from an APP1 "Exif" segment, or null.
int? _exifOrientation(Uint8List b, int start, int length) {
  if (length < 14 || !_ascii(b, start, 'Exif')) return null;
  final tiff = start + 6;
  final Endian endian;
  if (b[tiff] == 0x49 && b[tiff + 1] == 0x49) {
    endian = Endian.little;
  } else if (b[tiff] == 0x4D && b[tiff + 1] == 0x4D) {
    endian = Endian.big;
  } else {
    return null;
  }
  final d = ByteData.sublistView(b);
  final ifd = tiff + d.getUint32(tiff + 4, endian);
  final count = d.getUint16(ifd, endian);
  for (var k = 0; k < count; k++) {
    final entry = ifd + 2 + k * 12;
    if (d.getUint16(entry, endian) == 0x0112) {
      return d.getUint16(entry + 8, endian);
    }
  }
  return null;
}

ImageSize? _webp(Uint8List b) {
  final d = ByteData.sublistView(b);
  if (_ascii(b, 12, 'VP8 ')) {
    // Lossy: frame tag (3 bytes) + start code (3 bytes), then 14-bit sizes.
    return _positive(
      d.getUint16(26, Endian.little) & 0x3FFF,
      d.getUint16(28, Endian.little) & 0x3FFF,
    );
  }
  if (_ascii(b, 12, 'VP8L')) {
    // Lossless: signature byte 0x2F, then width-1 and height-1 in 14 bits each.
    final bits = d.getUint32(21, Endian.little);
    return _positive((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
  }
  if (_ascii(b, 12, 'VP8X')) {
    // Extended: canvas width-1 and height-1, 24 bits each.
    final w = b[24] | (b[25] << 8) | (b[26] << 16);
    final h = b[27] | (b[28] << 8) | (b[29] << 16);
    return _positive(w + 1, h + 1);
  }
  return null;
}

ImageSize? _positive(int w, int h) => w > 0 && h > 0 ? ImageSize(w, h) : null;

int _u16le(Uint8List b, int i) => b[i] | (b[i + 1] << 8);

bool _ascii(Uint8List b, int at, String s) {
  if (at + s.length > b.length) return false;
  for (var k = 0; k < s.length; k++) {
    if (b[at + k] != s.codeUnitAt(k)) return false;
  }
  return true;
}
