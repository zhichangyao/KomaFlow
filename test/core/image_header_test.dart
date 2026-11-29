import 'dart:typed_data';

import 'package:image_viewer/core/image/image_header.dart';
import 'package:test/test.dart';

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

List<int> u16be(int v) => [v >> 8 & 0xFF, v & 0xFF];
List<int> u16le(int v) => [v & 0xFF, v >> 8 & 0xFF];
List<int> u32be(int v) => [
  v >> 24 & 0xFF,
  v >> 16 & 0xFF,
  v >> 8 & 0xFF,
  v & 0xFF,
];
List<int> u32le(int v) => u32be(v).reversed.toList();
List<int> ascii(String s) => s.codeUnits;

Uint8List png(int w, int h) => bytes([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  ...u32be(13), ...ascii('IHDR'), ...u32be(w), ...u32be(h), 8, 6, 0, 0, 0,
]);

List<int> segment(int marker, List<int> payload) => [
  0xFF,
  marker,
  ...u16be(payload.length + 2),
  ...payload,
];

List<int> exifApp1(int orientation, {required bool littleEndian}) {
  final u16 = littleEndian ? u16le : u16be;
  final u32 = littleEndian ? u32le : u32be;
  return segment(0xE1, [
    ...ascii('Exif'), 0, 0,
    ...(littleEndian ? ascii('II') : ascii('MM')), ...u16(42), ...u32(8),
    ...u16(1), // one IFD entry
    ...u16(0x0112), ...u16(3), ...u32(1), ...u16(orientation), 0, 0,
    ...u32(0),
  ]);
}

Uint8List jpeg(int w, int h, {List<int> extra = const [], int sof = 0xC0}) =>
    bytes([
      0xFF, 0xD8,
      ...segment(0xE0, [...ascii('JFIF'), 0, 1, 2, 0, 0, 1, 0, 1, 0, 0]),
      ...extra,
      ...segment(0xC4, List.filled(20, 0)), // a DHT before SOF must be skipped
      ...segment(sof, [
        8,
        ...u16be(h),
        ...u16be(w),
        3,
        1,
        0x22,
        0,
        2,
        0x11,
        1,
        3,
        0x11,
        1,
      ]),
      0xFF, 0xDA, // start of scan
    ]);

void main() {
  test(
    'PNG',
    () => expect(readImageSize(png(800, 1200)), const ImageSize(800, 1200)),
  );

  group('JPEG', () {
    test(
      'baseline',
      () =>
          expect(readImageSize(jpeg(1000, 1500)), const ImageSize(1000, 1500)),
    );
    test(
      'progressive (SOF2)',
      () => expect(
        readImageSize(jpeg(640, 480, sof: 0xC2)),
        const ImageSize(640, 480),
      ),
    );
    test('EXIF orientation 6 swaps width and height (Intel and Motorola)', () {
      expect(
        readImageSize(jpeg(4000, 3000, extra: exifApp1(6, littleEndian: true))),
        const ImageSize(3000, 4000),
      );
      expect(
        readImageSize(
          jpeg(4000, 3000, extra: exifApp1(6, littleEndian: false)),
        ),
        const ImageSize(3000, 4000),
      );
    });
    test('readImageHeader reports the orientation', () {
      final h = readImageHeader(
        jpeg(4000, 3000, extra: exifApp1(6, littleEndian: true)),
      )!;
      expect(h.size, const ImageSize(3000, 4000));
      expect(h.orientation, 6);
      expect(readImageHeader(jpeg(10, 10))!.orientation, 1);
      expect(readImageHeader(png(5, 5))!.orientation, 1);
    });
    test('EXIF orientation 3 keeps width and height', () {
      expect(
        readImageSize(jpeg(4000, 3000, extra: exifApp1(3, littleEndian: true))),
        const ImageSize(4000, 3000),
      );
    });
    test('truncated before SOF', () {
      final full = jpeg(100, 100);
      expect(readImageSize(Uint8List.sublistView(full, 0, 30)), isNull);
    });
  });

  test('GIF', () {
    expect(
      readImageSize(
        bytes([...ascii('GIF89a'), ...u16le(320), ...u16le(240), 0, 0]),
      ),
      const ImageSize(320, 240),
    );
  });

  test('BMP (top-down, negative height)', () {
    expect(
      readImageSize(
        bytes([
          ...ascii('BM'),
          ...List.filled(16, 0),
          ...u32le(640),
          ...u32le(-480 & 0xFFFFFFFF),
          ...List.filled(4, 0),
        ]),
      ),
      const ImageSize(640, 480),
    );
  });

  group('WebP', () {
    List<int> riff(String chunk, List<int> data) => [
      ...ascii('RIFF'),
      ...u32le(4 + 8 + data.length),
      ...ascii('WEBP'),
      ...ascii(chunk),
      ...u32le(data.length),
      ...data,
    ];

    test('lossy VP8', () {
      final data = [
        0,
        0,
        0,
        0x9D,
        0x01,
        0x2A,
        ...u16le(1920),
        ...u16le(1080),
        0,
        0,
      ];
      expect(
        readImageSize(bytes(riff('VP8 ', data))),
        const ImageSize(1920, 1080),
      );
    });
    test('lossless VP8L', () {
      const w = 500, h = 700;
      final bits = (w - 1) | ((h - 1) << 14);
      expect(
        readImageSize(
          bytes(riff('VP8L', [0x2F, ...u32le(bits), 0, 0, 0, 0, 0])),
        ),
        const ImageSize(w, h),
      );
    });
    test('extended VP8X', () {
      List<int> u24(int v) => [v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF];
      expect(
        readImageSize(
          bytes(riff('VP8X', [0, 0, 0, 0, ...u24(2999), ...u24(1999)])),
        ),
        const ImageSize(3000, 2000),
      );
    });
  });

  test('unknown or empty data', () {
    expect(readImageSize(Uint8List(0)), isNull);
    expect(
      readImageSize(bytes(ascii('hello world, not an image at all'))),
      isNull,
    );
  });

  test('isWide uses width > height × ratio', () {
    expect(const ImageSize(1001, 1000).isWide(), isTrue);
    expect(const ImageSize(1000, 1000).isWide(), isFalse);
    expect(const ImageSize(1300, 1000).isWide(1.5), isFalse);
  });
}
