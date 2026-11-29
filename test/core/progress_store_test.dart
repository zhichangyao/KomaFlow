import 'dart:io';

import 'package:image_viewer/core/book/book_source.dart';
import 'package:image_viewer/core/layout/page_frames.dart';
import 'package:image_viewer/core/layout/view_mode.dart';
import 'package:image_viewer/core/progress/progress_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late File file;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('iv_progress_');
    file = File(p.join(tmp.path, 'sub', 'progress.json'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<ProgressStore> load() =>
      ProgressStore.load(file, saveDelay: const Duration(milliseconds: 10));

  test('missing file starts empty', () async {
    final store = await load();
    expect(store.length, 0);
    expect(store['/x'], isNull);
  });

  test('round-trips progress and per-book settings', () async {
    final store = await load();
    store.update(
      '/books/a.cbz',
      const BookProgress(
        pagePath: 'ch1/12.jpg',
        mode: ViewMode.double,
        direction: ReadingDirection.rightToLeft,
        singleFirstPage: true,
      ),
    );
    store.update(
      '/books/b',
      const BookProgress(pagePath: '3.png', finished: true),
    );
    await store.flush();

    final again = await load();
    final a = again['/books/a.cbz']!;
    expect(a.pagePath, 'ch1/12.jpg');
    expect(a.finished, isFalse);
    expect(a.mode, ViewMode.double);
    expect(a.direction, ReadingDirection.rightToLeft);
    expect(a.singleFirstPage, isTrue);
    expect(a.updatedAt, isNotNull);
    expect(again['/books/b']!.finished, isTrue);
    expect(again['/books/b']!.mode, isNull);
  });

  test('saves by itself after the debounce delay', () async {
    final store = await load();
    store.update('/b', const BookProgress(pagePath: '1.jpg'));
    expect(file.existsSync(), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(file.existsSync(), isTrue);
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });

  test('corrupt file starts empty instead of failing', () async {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{not json');
    expect((await load()).length, 0);
  });

  test('keeps only the most recent books', () async {
    final store = await ProgressStore.load(file, maxBooks: 2);
    store.update('/a', const BookProgress(pagePath: '1'));
    store.update('/b', const BookProgress(pagePath: '1'));
    store.update('/a', const BookProgress(pagePath: '2')); // /a is recent again
    store.update('/c', const BookProgress(pagePath: '1'));
    expect(store['/b'], isNull);
    expect(store['/a']!.pagePath, '2');
    expect(store['/c'], isNotNull);
    await store.flush();
  });

  group('startPageIndex (Q7)', () {
    final pages = ['1.jpg', '2.jpg', '3.jpg'].map(PageRef.new).toList();

    test(
      'no progress: first page',
      () => expect(startPageIndex(null, pages), 0),
    );

    test('resumes at the saved page by name', () {
      expect(startPageIndex(const BookProgress(pagePath: '2.jpg'), pages), 1);
    });

    test('saved page no longer exists: first page', () {
      expect(
        startPageIndex(const BookProgress(pagePath: 'gone.jpg'), pages),
        0,
      );
    });

    test('finished book starts over', () {
      expect(
        startPageIndex(
          const BookProgress(pagePath: '3.jpg', finished: true),
          pages,
        ),
        0,
      );
    });
  });
}
