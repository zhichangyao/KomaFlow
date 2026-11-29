import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:charset/charset.dart';
import 'package:image_viewer/core/book/book_opener.dart';
import 'package:image_viewer/core/book/book_source.dart';
import 'package:image_viewer/core/book/filename_encoding.dart';
import 'package:image_viewer/core/book/image_formats.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

late Directory tmp;
final opened = <BookSource>[];

Future<BookSource> open(String path) async {
  final book = await openBook(path);
  opened.add(book);
  return book;
}

Uint8List bytesFor(String name) =>
    Uint8List.fromList(utf8.encode('data:$name'));

void writeFiles(String dir, List<String> names) {
  for (final n in names) {
    final f = File(p.join(dir, n));
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(bytesFor(n));
  }
}

/// Writes a zip with [names] (content = bytesFor(name)). Entries in [stored]
/// are written without compression.
String writeZip(
  String path,
  List<String> names, {
  Set<String> stored = const {},
}) {
  final archive = Archive();
  for (final n in names) {
    final data = bytesFor(n);
    final f = ArchiveFile(n, data.length, data);
    if (stored.contains(n)) f.compression = CompressionType.none;
    archive.addFile(f);
  }
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(ZipEncoder().encode(archive));
  return path;
}

/// Replaces every occurrence of [from] with [to] (same length) in [bytes].
Uint8List patch(List<int> bytes, List<int> from, List<int> to) {
  assert(from.length == to.length);
  final out = Uint8List.fromList(bytes);
  for (var i = 0; i + from.length <= out.length; i++) {
    var match = true;
    for (var k = 0; k < from.length && match; k++) {
      match = out[i + k] == from[k];
    }
    if (match) out.setRange(i, i + to.length, to);
  }
  return out;
}

/// Clears the "names are UTF-8" flag (general purpose bit 11) in every local
/// and central header, like zips written by most non-UTF-8 tools.
Uint8List clearUtf8Flag(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  for (var i = 0; i + 12 <= zip.length; i++) {
    final sig = data.getUint32(i, Endian.little);
    final flagAt = sig == 0x04034b50 ? i + 6 : (sig == 0x02014b50 ? i + 8 : -1);
    if (flagAt < 0) continue;
    data.setUint16(
      flagAt,
      data.getUint16(flagAt, Endian.little) & ~0x800,
      Endian.little,
    );
  }
  return zip;
}

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('iv_book_'));
  tearDown(() async {
    for (final b in opened) {
      await b.close();
    }
    opened.clear();
    tmp.deleteSync(recursive: true);
  });

  group('image_formats', () {
    test('recognizes image and archive names case-insensitively', () {
      expect(isImageName('a.JPG'), isTrue);
      expect(isImageName('dir.d/a.webp'), isTrue);
      expect(isImageName('a.txt'), isFalse);
      expect(isImageName('.jpg'), isFalse);
      expect(isImageName('photo.HEIC'), isTrue);
      expect(isImageName('scan.jxl'), isTrue);
      expect(imageExtensionOf('a/b.AVIF'), '.avif');
      expect(isArchiveName('Book.CBZ'), isTrue);
    });

    test('ignores hidden files and macOS metadata', () {
      expect(isIgnoredPath('__MACOSX/a/._1.jpg'), isTrue);
      expect(isIgnoredPath('a/.DS_Store'), isTrue);
      expect(isIgnoredPath('a/1.jpg'), isFalse);
    });
  });

  group('folder book', () {
    test('lists only images directly inside, in natural order', () async {
      final dir = p.join(tmp.path, 'book');
      writeFiles(dir, [
        'p10.jpg',
        'p2.JPG',
        'p1.png',
        'notes.txt',
        '.hidden.jpg',
        'sub/p0.jpg',
      ]);
      final book = await open(dir);
      expect(book.kind, BookKind.folder);
      expect(book.path, dir);
      expect(book.pages.map((e) => e.path), ['p1.png', 'p2.JPG', 'p10.jpg']);
      expect(await book.readPage(2), bytesFor('p10.jpg'));
      expect(book.filePathOf(2), p.join(dir, 'p10.jpg'));
    });

    test('empty folder throws NoPagesException', () async {
      final dir = Directory(p.join(tmp.path, 'empty'))..createSync();
      expect(() => openBook(dir.path), throwsA(isA<NoPagesException>()));
    });

    test('missing path throws BookOpenException', () async {
      expect(
        () => openBook(p.join(tmp.path, 'nope')),
        throwsA(isA<BookOpenException>()),
      );
    });
  });

  group('zip book', () {
    test('lists image entries recursively in path order', () async {
      final zip = writeZip(p.join(tmp.path, 'b.cbz'), [
        'book/10.jpg',
        'book/2.jpg',
        'book/1.jpg',
        'book/sub/1.jpg',
        '__MACOSX/book/._1.jpg',
        'readme.txt',
        'cover.png',
      ]);
      final book = await open(zip);
      expect(book.kind, BookKind.archive);
      expect(book.filePathOf(0), isNull);
      expect(book.pages.map((e) => e.path), [
        'cover.png',
        'book/1.jpg',
        'book/2.jpg',
        'book/10.jpg',
        'book/sub/1.jpg',
      ]);
    });

    test('reads deflated and stored entries, concurrently', () async {
      final names = List.generate(30, (i) => 'p${i + 1}.jpg');
      final zip = writeZip(
        p.join(tmp.path, 'b.zip'),
        names,
        stored: {'p3.jpg', 'p4.jpg'},
      );
      final book = await open(zip);
      final all = await Future.wait(
        List.generate(names.length, (i) => book.readPage(i)),
      );
      for (var i = 0; i < names.length; i++) {
        expect(all[i], bytesFor(names[i]), reason: names[i]);
      }
    });

    test('reading after close fails', () async {
      final book = await open(writeZip(p.join(tmp.path, 'b.zip'), ['1.jpg']));
      await book.close();
      expect(book.readPage(0), throwsA(isA<StateError>()));
    });

    test('zip without images throws NoPagesException', () async {
      final zip = writeZip(p.join(tmp.path, 'b.zip'), ['a.txt']);
      expect(() => openBook(zip), throwsA(isA<NoPagesException>()));
    });

    test('corrupt zip throws BookOpenException', () async {
      final f = File(p.join(tmp.path, 'bad.zip'))
        ..writeAsStringSync('not a zip');
      expect(
        () => openBook(f.path),
        throwsA(
          isA<BookOpenException>().having(
            (e) => e is NoPagesException,
            'is NoPages',
            isFalse,
          ),
        ),
      );
    });

    test('GBK entry names (no UTF-8 flag) are decoded', () async {
      final gbkName = gbk.encode('第1话'); // 5 bytes
      final raw = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('XXXXX.jpg', 3, [1, 2, 3])),
      );
      final path = p.join(tmp.path, 'gbk.zip');
      File(path).writeAsBytesSync(
        clearUtf8Flag(patch(raw, ascii.encode('XXXXX'), gbkName)),
      );
      final book = await open(path);
      expect(book.pages.single.path, '第1话.jpg');
      expect(await book.readPage(0), [1, 2, 3]);
    });

    test('UTF-8 names without the UTF-8 flag stay UTF-8', () async {
      final utf8Name = utf8.encode('第一'); // 6 bytes
      final raw = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('XXXXXX.jpg', 1, [9])),
      );
      final path = p.join(tmp.path, 'mac.zip');
      File(path).writeAsBytesSync(
        clearUtf8Flag(patch(raw, ascii.encode('XXXXXX'), utf8Name)),
      );
      final book = await open(path);
      expect(book.pages.single.path, '第一.jpg');
    });
  });

  group('Utf8ThenGbkEncoding', () {
    const enc = Utf8ThenGbkEncoding();
    test('prefers UTF-8, falls back to GBK', () {
      expect(enc.decode(utf8.encode('漫画01')), '漫画01');
      expect(enc.decode(gbk.encode('漫画01')), '漫画01');
    });
  });

  group('folder of volumes (Q12) and next book', () {
    late String series;
    setUp(() {
      series = p.join(tmp.path, 'Series');
      writeFiles(p.join(series, 'Vol2'), ['1.jpg', '2.jpg']);
      writeFiles(p.join(series, 'Vol10'), ['1.jpg']);
      Directory(p.join(series, 'Vol3')).createSync(); // empty volume
      writeZip(p.join(series, 'Vol1.cbz'), ['01.jpg']);
      File(p.join(series, 'info.txt')).writeAsStringSync('x');
    });

    test('a folder without images opens its first volume', () async {
      final book = await open(series);
      expect(book.path, p.join(series, 'Vol1.cbz'));
      expect(book.kind, BookKind.archive);
    });

    test('descends through nested folders', () async {
      final top = p.join(tmp.path, 'Top');
      writeFiles(p.join(top, 'A', 'Chapter 2'), ['1.jpg']);
      writeFiles(p.join(top, 'A', 'Chapter 10'), ['1.jpg']);
      final book = await open(top);
      expect(book.path, p.join(top, 'A', 'Chapter 2'));
    });

    test('a tree with no images anywhere throws NoPagesException', () async {
      Directory(p.join(tmp.path, 'Hollow', 'a', 'b'))
          .createSync(recursive: true);
      expect(
        () => openBook(p.join(tmp.path, 'Hollow')),
        throwsA(isA<NoPagesException>()),
      );
    });

    test(
      'next / previous book in natural order, skipping empty ones',
      () async {
        Future<String?> adjacent(String name, int dir) async {
          final b = await openAdjacentBook(p.join(series, name), dir);
          if (b != null) opened.add(b);
          return b == null ? null : p.basename(b.path);
        }

        expect(await adjacent('Vol1.cbz', 1), 'Vol2');
        expect(await adjacent('Vol2', 1), 'Vol10'); // Vol3 is empty
        expect(await adjacent('Vol10', 1), isNull);
        expect(await adjacent('Vol2', -1), 'Vol1.cbz');
        expect(await adjacent('Vol1.cbz', -1), isNull);
      },
    );

    test('paths are normalized', () async {
      final b = await openAdjacentBook('${p.join(series, 'Vol2')}/', 1);
      opened.add(b!);
      expect(p.basename(b.path), 'Vol10');
    });
  });
}
