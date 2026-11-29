import 'dart:convert';

import 'package:charset/charset.dart';

/// Decodes zip entry names that are not flagged as UTF-8.
///
/// Many zips made on macOS store UTF-8 names without setting the UTF-8 flag,
/// while many zips made on Chinese Windows store GBK names. UTF-8 Chinese text
/// is often also a valid GBK byte sequence, so strict UTF-8 is tried first and
/// GBK only when the bytes are not valid UTF-8. (A manual encoding switch,
/// e.g. Shift-JIS, can come later.)
class Utf8ThenGbkEncoding extends Encoding {
  const Utf8ThenGbkEncoding();

  @override
  String get name => 'utf-8-then-gbk';

  @override
  Converter<List<int>, String> get decoder => const _Decoder();

  /// Names are only ever decoded; encoding uses UTF-8.
  @override
  Converter<String, List<int>> get encoder => utf8.encoder;
}

class _Decoder extends Converter<List<int>, String> {
  const _Decoder();

  @override
  String convert(List<int> input) {
    try {
      return utf8.decode(input);
    } on FormatException {
      return gbk.decode(input); // throws FormatException if not GBK either
    }
  }
}
