import 'package:image_viewer/core/layout/page_frames.dart';
import 'package:test/test.dart';

FrameBuilder builder(
  int count, {
  PageMode mode = PageMode.double,
  bool cover = false,
  bool wideAlone = true,
  Set<int> wide = const {},
  Set<int> unknown = const {},
}) => FrameBuilder(
  pageCount: count,
  options: FrameOptions(
    mode: mode,
    singleFirstPage: cover,
    wideAlone: wideAlone,
  ),
  isWide: (i) => unknown.contains(i) ? null : wide.contains(i),
);

List<List<int>> walkForward(FrameBuilder b) {
  final out = <List<int>>[];
  for (PageFrame? f = b.firstFrame(); f != null; f = b.next(f)) {
    out.add(f.indices);
  }
  return out;
}

List<List<int>> walkBackward(FrameBuilder b) {
  final out = <List<int>>[];
  for (PageFrame? f = b.lastFrame(); f != null; f = b.previous(f)) {
    out.add(f.indices);
  }
  return out;
}

void main() {
  group('single page mode', () {
    test('one page per frame, ends return null', () {
      final b = builder(3, mode: PageMode.single);
      expect(walkForward(b), [
        [0],
        [1],
        [2],
      ]);
      expect(walkBackward(b), [
        [2],
        [1],
        [0],
      ]);
      expect(b.next(b.lastFrame()), isNull);
      expect(b.previous(b.firstFrame()), isNull);
    });

    test('shiftOne equals next / previous', () {
      final b = builder(3, mode: PageMode.single);
      expect(b.shiftOne(b.frameAt(1), 1), b.frameAt(2));
      expect(b.shiftOne(b.frameAt(1), -1), b.frameAt(0));
    });

    test('a single-page book', () {
      final b = builder(1);
      expect(walkForward(b), [
        [0],
      ]);
      expect(b.shiftOne(b.firstFrame(), 1), isNull);
    });
  });

  group('double page mode', () {
    test('odd book: pairing depends on where you came from', () {
      final b = builder(5);
      expect(walkForward(b), [
        [0, 1],
        [2, 3],
        [4],
      ]);
      expect(walkBackward(b), [
        [3, 4],
        [1, 2],
        [0],
      ]);
    });

    test('even book pairs cleanly both ways', () {
      final b = builder(4);
      expect(walkForward(b), [
        [0, 1],
        [2, 3],
      ]);
      expect(walkBackward(b), [
        [2, 3],
        [0, 1],
      ]);
    });

    test('cover alone', () {
      final b = builder(5, cover: true);
      expect(walkForward(b), [
        [0],
        [1, 2],
        [3, 4],
      ]);
      expect(walkBackward(b), [
        [3, 4],
        [1, 2],
        [0],
      ]);
    });

    test('wide pages take a frame alone', () {
      expect(walkForward(builder(6, wide: {2})), [
        [0, 1],
        [2],
        [3, 4],
        [5],
      ]);
      expect(walkForward(builder(6, wide: {1})), [
        [0],
        [1],
        [2, 3],
        [4, 5],
      ]);
      expect(walkBackward(builder(6, wide: {3})), [
        [4, 5],
        [3],
        [1, 2],
        [0],
      ]);
    });

    test('wide pages pair normally when wideAlone is off', () {
      expect(walkForward(builder(4, wide: {1}, wideAlone: false)), [
        [0, 1],
        [2, 3],
      ]);
    });

    test('unknown sizes count as portrait until known, then rebuild', () {
      final wide = <int>{};
      final b = FrameBuilder(
        pageCount: 4,
        options: const FrameOptions(mode: PageMode.double),
        isWide: (i) => wide.contains(i) ? true : (i == 1 ? null : false),
      );
      final f = b.firstFrame();
      expect(f.indices, [0, 1]);
      wide.add(1); // page 1 turned out to be a spread scan
      expect(b.rebuild(f).indices, [0]);
    });

    test('rebuild keeps the backward anchor', () {
      final b = builder(5);
      final f = b.lastFrame(); // [3,4], anchored on 4 going backward
      expect(b.rebuild(f).indices, [3, 4]);
    });

    test('shiftOne moves by exactly one page', () {
      final b = builder(6);
      final f = b.frameAt(2); // [2,3]
      expect(b.shiftOne(f, 1)!.indices, [3, 4]);
      expect(b.shiftOne(f, -1)!.indices, [1, 2]);
      expect(b.shiftOne(b.frameAt(0), -1), isNull);
      expect(b.shiftOne(b.frameAt(5), 1), isNull);
    });

    test('frameAt clamps out-of-range indexes', () {
      final b = builder(3);
      expect(b.frameAt(10).indices, [2]);
      expect(b.frameAt(-3).indices, [0, 1]);
    });
  });

  group('screen order and arrows', () {
    test('right-to-left puts the lower page number on the right', () {
      final f = builder(4).frameAt(0);
      expect(f.screenOrder(ReadingDirection.leftToRight), [0, 1]);
      expect(f.screenOrder(ReadingDirection.rightToLeft), [1, 0]);
    });

    test('arrows follow the screen (Q5)', () {
      const ltr = ReadingDirection.leftToRight;
      const rtl = ReadingDirection.rightToLeft;
      expect(stepForScreenSide(left: true, direction: ltr), -1);
      expect(stepForScreenSide(left: false, direction: ltr), 1);
      expect(stepForScreenSide(left: true, direction: rtl), 1);
      expect(stepForScreenSide(left: false, direction: rtl), -1);
    });
  });
}
