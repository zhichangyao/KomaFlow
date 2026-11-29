import 'dart:io';
import 'dart:typed_data';

import 'package:komaflow/core/book/book_source.dart';
import 'package:komaflow/core/image/image_header.dart';
import 'package:komaflow/core/layout/page_frames.dart';
import 'package:komaflow/core/layout/view_mode.dart';
import 'package:komaflow/core/playback/playback_settings.dart';
import 'package:komaflow/core/progress/progress_store.dart';
import 'package:komaflow/core/reader/reader_session.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/fake_time.dart';

class FakeBook implements BookSource {
  FakeBook(this.path, int count)
    : pages = List.generate(count, (i) => PageRef('${i + 1}.jpg'));

  @override
  final String path;
  @override
  final List<PageRef> pages;
  @override
  BookKind get kind => BookKind.folder;
  bool closed = false;

  @override
  Future<Uint8List> readPage(int index) async => Uint8List(0);

  @override
  String? filePathOf(int index) => null;

  @override
  Future<void> close() async => closed = true;
}

void main() {
  late Directory tmp;
  late ProgressStore store;
  late FakeTime time;
  late List<ReaderNotice> notices;
  late Map<String, FakeBook?> adjacent;

  ReaderSession newSession({ReaderDefaults defaults = const ReaderDefaults()}) {
    final s = ReaderSession(
      progress: store,
      defaults: defaults,
      clock: () => time.now,
      createTimer: time.create,
      openAdjacent: (path, dir) async => adjacent[path],
    );
    s.isPageReady = (_) => true;
    s.onNotice = notices.add;
    return s;
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('iv_session_');
    store = await ProgressStore.load(File(p.join(tmp.path, 'progress.json')));
    time = FakeTime();
    notices = [];
    adjacent = {};
  });
  tearDown(() async {
    await store.flush();
    tmp.deleteSync(recursive: true);
  });

  test('opens with the app defaults (Q6: left to right)', () async {
    final s = newSession();
    await s.open(FakeBook('/a', 5));
    expect(s.mode, ViewMode.single);
    expect(s.direction, ReadingDirection.leftToRight);
    expect(s.frame!.indices, [0]);
  });

  test('next / previous and notices at the ends', () async {
    final s = newSession();
    await s.open(FakeBook('/a', 2));
    expect(s.previous(), isFalse);
    expect(notices, [ReaderNotice.firstPage]);
    expect(s.next(), isTrue);
    expect(s.next(), isFalse);
    expect(notices.last, ReaderNotice.lastPage);
  });

  test('arrows follow the screen (Q5)', () async {
    final s = newSession();
    await s.open(FakeBook('/a', 5));
    s.screenSide(left: false);
    expect(s.frame!.first, 1);
    s.setDirection(ReadingDirection.rightToLeft);
    s.screenSide(left: true);
    expect(s.frame!.first, 2);
  });

  test('double mode regroups when a page turns out to be wide', () async {
    final s = newSession();
    await s.open(FakeBook('/a', 6));
    s.setMode(ViewMode.double);
    expect(s.frame!.indices, [0, 1]);
    s.reportSize(1, const ImageSize(2000, 1400));
    expect(s.frame!.indices, [0]);
    s.next();
    expect(s.frame!.indices, [1]);
    s.next();
    expect(s.frame!.indices, [2, 3]);
  });

  test('Shift+arrow moves a spread by one page (Q10)', () async {
    final s = newSession();
    await s.open(FakeBook('/a', 6));
    s.setMode(ViewMode.double);
    s.shiftOneScreenSide(left: false);
    expect(s.frame!.indices, [1, 2]);
  });

  group('auto-play', () {
    test('turns pages and stops at the end by default (Q4)', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 3));
      s.togglePlay();
      expect(s.isPlaying, isTrue);
      time.elapseSeconds(5);
      expect(s.frame!.first, 1);
      time.elapseSeconds(10);
      expect(s.frame!.first, 2);
      expect(s.isPlaying, isFalse);
      expect(notices.last, ReaderNotice.autoPlayStopped);
    });

    test('loop goes back to the first page', () async {
      final s = newSession()..endAction = EndAction.loop;
      await s.open(FakeBook('/a', 2));
      s.togglePlay();
      time.elapseSeconds(10);
      expect(s.frame!.first, 0);
      expect(s.isPlaying, isTrue);
      expect(notices, contains(ReaderNotice.looped));
    });

    test('next book opens the following book at its first page', () async {
      final a = FakeBook('/s/a', 2);
      final b = FakeBook('/s/b', 4);
      adjacent['/s/a'] = b;
      store.update('/s/b', const BookProgress(pagePath: '3.jpg'));
      final s = newSession()..endAction = EndAction.nextBook;
      await s.open(a);
      s.togglePlay();
      time.elapseSeconds(10);
      await pumpEventQueue();
      expect(s.book, same(b));
      expect(s.frame!.first, 0);
      expect(s.isPlaying, isTrue);
      expect(a.closed, isTrue);
      expect(store['/s/a']!.finished, isTrue);
      expect(notices, contains(ReaderNotice.openedNextBook));
      time.elapseSeconds(5);
      expect(s.frame!.first, 1);
    });

    test('next book when there is none stops', () async {
      final s = newSession()..endAction = EndAction.nextBook;
      await s.open(FakeBook('/s/last', 1));
      s.togglePlay();
      time.elapseSeconds(5);
      await pumpEventQueue();
      expect(s.isPlaying, isFalse);
      expect(notices.last, ReaderNotice.noNextBook);
    });

    test('a page is timed from when it is ready', () async {
      final ready = <int>{0};
      final s = newSession();
      s.isPageReady = ready.contains;
      await s.open(FakeBook('/a', 5));
      s.togglePlay();
      time.elapseSeconds(5);
      expect(s.frame!.first, 1);
      time.elapseSeconds(20); // page 1 still decoding
      expect(s.frame!.first, 1);
      ready.add(1);
      s.pageReady(1);
      time.elapseSeconds(5);
      expect(s.frame!.first, 2);
    });

    test('+ / - raise / lower the shown speed value live (Q2, Q3)', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 5));
      // Paged: the value is seconds per page, so + means a longer stay.
      s.stepUp();
      expect(s.autoPlay.interval, const Duration(milliseconds: 5500));
      s.stepDown();
      s.stepDown();
      expect(s.autoPlay.interval, const Duration(milliseconds: 4500));
      // Webtoon: the value is pixels per second, so + means faster.
      s.setMode(ViewMode.webtoon);
      s.stepUp();
      expect(s.autoScroll.speed, 110);
      s.stepDown();
      s.stepDown();
      expect(s.autoScroll.speed, 91);
    });

    test('pausePlayback stops both kinds of playback', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 5));
      s.togglePlay();
      s.pausePlayback();
      expect(s.isPlaying, isFalse);
      s.setMode(ViewMode.webtoon);
      s.togglePlay();
      expect(s.autoScroll.isPlaying, isTrue);
      s.pausePlayback();
      expect(s.autoScroll.isPlaying, isFalse);
    });

    test('preload wraps around only while looping', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 10));
      s.lastPage();
      expect(s.preloadPlan(behind: 0), [9]);
      s.endAction = EndAction.loop;
      s.togglePlay();
      expect(s.preloadPlan(ahead: 2, behind: 0), [9, 0, 1]);
    });
  });

  group('progress (Q7)', () {
    test('restores page and per-book settings', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 10));
      s.setMode(ViewMode.double);
      s.goToPage(4);
      await s.close();

      final again = newSession();
      await again.open(FakeBook('/a', 10));
      expect(again.frame!.first, 4);
      expect(again.mode, ViewMode.double);
    });

    test('the reading direction is app-wide, not per book (Q6)', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 10));
      s.setDirection(ReadingDirection.rightToLeft); // the setting changed
      await s.close();

      // Reopened with the app-wide direction, whatever it was before.
      final again = newSession();
      await again.open(FakeBook('/a', 10));
      expect(again.direction, ReadingDirection.leftToRight);
      again.defaults = const ReaderDefaults(
        direction: ReadingDirection.rightToLeft,
      );
      await again.open(FakeBook('/b', 10));
      expect(again.direction, ReadingDirection.rightToLeft);
    });

    test('a finished book starts over', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 3));
      s.lastPage();
      await s.close();
      expect(store['/a']!.finished, isTrue);

      final again = newSession();
      await again.open(FakeBook('/a', 3));
      expect(again.frame!.first, 0);
    });
  });

  group('webtoon', () {
    test('scrolling updates the position without a jump', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 10));
      s.setMode(ViewMode.webtoon);
      final token = s.jumpToken;
      s.webtoonVisible([3, 4]);
      expect(s.frame!.first, 3);
      expect(s.jumpToken, token);
      expect(store['/a']!.pagePath, '4.jpg');
      s.next(); // keys still work and do request a jump
      expect(s.frame!.first, 4);
      expect(s.jumpToken, isNot(token));
    });

    test('preload covers every visible page of the strip', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 20));
      s.setMode(ViewMode.webtoon);
      s.webtoonVisible([3, 4, 5]);
      expect(s.visiblePages, [3, 4, 5]);
      expect(s.preloadPlan(ahead: 2, behind: 1), [3, 4, 5, 6, 7, 2]);
    });

    test('reaching the end stops (default) or loops', () async {
      final s = newSession();
      await s.open(FakeBook('/a', 3));
      s.setMode(ViewMode.webtoon);
      s.togglePlay();
      s.webtoonVisible([2]);
      await s.webtoonReachedEnd();
      expect(s.isPlaying, isFalse);

      s.endAction = EndAction.loop;
      s.togglePlay();
      await s.webtoonReachedEnd();
      expect(s.frame!.first, 0);
      expect(s.isPlaying, isTrue);
    });
  });
}
