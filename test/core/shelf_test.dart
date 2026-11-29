import 'dart:io';
import 'dart:typed_data';

import 'package:image_viewer/core/book/book_source.dart';
import 'package:image_viewer/core/library/shelf.dart';
import 'package:image_viewer/core/progress/progress_store.dart';
import 'package:image_viewer/core/reader/reader_session.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

class FakeBook implements BookSource {
  FakeBook(this.path, int count)
    : pages = List.generate(count, (i) => PageRef('${i + 1}.jpg'));
  @override
  final String path;
  @override
  final List<PageRef> pages;
  @override
  BookKind get kind => BookKind.folder;
  @override
  Future<Uint8List> readPage(int index) async => Uint8List(0);
  @override
  String? filePathOf(int index) => null;
  @override
  Future<void> close() async {}
}

void touch(String path) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync('x');

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('iv_shelf_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('lists archives, book folders and series folders in natural order', () {
    final lib = tmp.path;
    touch(p.join(lib, 'Vol10.cbz'));
    touch(p.join(lib, 'Vol2.zip'));
    touch(p.join(lib, 'One Shot', '01.jpg'));
    touch(p.join(lib, 'Series', 'Vol1', '01.jpg'));
    touch(p.join(lib, 'Series', 'Vol2.cbz'));
    Directory(p.join(lib, 'Empty')).createSync();
    touch(p.join(lib, 'notes.txt'));
    touch(p.join(lib, '.hidden.cbz'));

    final shelf = listShelf(lib);
    expect(shelf.map((e) => (e.name, e.kind)), [
      ('One Shot', ShelfKind.bookFolder),
      ('Series', ShelfKind.seriesFolder),
      ('Vol2.zip', ShelfKind.archive),
      ('Vol10.cbz', ShelfKind.archive),
    ]);
    expect(listShelf(p.join(lib, 'Series')).map((e) => e.name), [
      'Vol1',
      'Vol2.cbz',
    ]);
  });

  test('import copies into the library without overwriting', () async {
    final src = p.join(tmp.path, 'inbox', 'Book.cbz');
    touch(src);
    final lib = p.join(tmp.path, 'lib');
    final a = await importIntoLibrary(src, lib);
    final b = await importIntoLibrary(src, lib);
    final c = await importIntoLibrary(src, lib);
    expect([a, b, c].map(p.basename), [
      'Book.cbz',
      'Book (2).cbz',
      'Book (3).cbz',
    ]);
    expect(File(src).existsSync(), isTrue); // the caller deletes the temp copy
  });

  test('progress keys are relative inside the library', () {
    final key = libraryProgressKey('/var/app/A/Documents');
    expect(key('/var/app/A/Documents/Series/Vol1'), 'library:Series/Vol1');
    expect(key('/var/app/A/Documents/x.cbz'), 'library:x.cbz');
    expect(key('/elsewhere/x.cbz'), '/elsewhere/x.cbz');
  });

  test('reading progress survives the library folder moving (iOS)', () async {
    final store = await ProgressStore.load(
      File(p.join(tmp.path, 'progress.json')),
    );
    final before = ReaderSession(
      progress: store,
      progressKey: libraryProgressKey('/var/app/OLD-UUID/Documents'),
    )..isPageReady = ((_) => true);
    await before.open(FakeBook('/var/app/OLD-UUID/Documents/Vol1.cbz', 20));
    before.goToPage(11);
    await before.close();

    final saved = store['library:Vol1.cbz']!;
    expect((saved.pageIndex, saved.pageCount), (11, 20));

    // After an app update the container has a new path.
    final after = ReaderSession(
      progress: store,
      progressKey: libraryProgressKey('/var/app/NEW-UUID/Documents'),
    )..isPageReady = ((_) => true);
    await after.open(FakeBook('/var/app/NEW-UUID/Documents/Vol1.cbz', 20));
    expect(after.frame!.first, 11);
    await store.flush();
  });
}
