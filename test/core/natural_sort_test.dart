import 'dart:math';

import 'package:image_viewer/core/sort/natural_sort.dart';
import 'package:test/test.dart';

List<String> sortedNatural(List<String> input) =>
    [...input]..sort(compareNatural);

List<String> sortedPaths(List<String> input) => [...input]..sort(comparePaths);

void main() {
  group('compareNatural', () {
    test('numbers compare by value: 1, 2, 10', () {
      expect(sortedNatural(['10', '2', '1']), ['1', '2', '10']);
      expect(sortedNatural(['img10.jpg', 'img2.jpg', 'img1.jpg']), [
        'img1.jpg',
        'img2.jpg',
        'img10.jpg',
      ]);
    });

    test('typical manga page names', () {
      final pages = List.generate(120, (i) => 'p${i + 1}.jpg')
        ..shuffle(Random(1));
      expect(sortedNatural(pages), List.generate(120, (i) => 'p${i + 1}.jpg'));
    });

    test('several number groups', () {
      expect(sortedNatural(['a1b10', 'a1b2', 'a2b1']), [
        'a1b2',
        'a1b10',
        'a2b1',
      ]);
      expect(sortedNatural(['vol2_ch10', 'vol2_ch9', 'vol10_ch1']), [
        'vol2_ch9',
        'vol2_ch10',
        'vol10_ch1',
      ]);
    });

    test('leading zeros: equal values, more zeros first', () {
      expect(sortedNatural(['1', '01', '001']), ['001', '01', '1']);
      expect(sortedNatural(['x08', 'x7', 'x007']), ['x007', 'x7', 'x08']);
      expect(sortedNatural(['0', '00']), ['00', '0']);
    });

    test('leading zeros only break ties after the rest of the name', () {
      // "01b" vs "1a": the numbers are equal, so the letters decide.
      expect(sortedNatural(['01b', '1a']), ['1a', '01b']);
    });

    test('case-insensitive, deterministic on exact ties', () {
      expect(sortedNatural(['a10', 'A2']), ['A2', 'a10']);
      expect(sortedNatural(['b', 'A', 'a', 'B']), ['A', 'a', 'B', 'b']);
    });

    test('full-width digits and letters', () {
      expect(sortedNatural(['10', '２']), ['２', '10']);
      expect(sortedNatural(['第１０話', '第2話']), ['第2話', '第１０話']);
      expect(compareNatural('ＡＢＣ', 'abc'), isNot(0)); // falls back, but...
      expect(sortedNatural(['abd', 'ＡＢＣ']), ['ＡＢＣ', 'abd']); // ...sorts as abc
    });

    test('CJK names with numbers', () {
      expect(sortedNatural(['第10話', '第2話', '第1話']), ['第1話', '第2話', '第10話']);
    });

    test('dotted numbers sort like version numbers', () {
      expect(sortedNatural(['1.10', '1.5', '1', '2']), [
        '1',
        '1.5',
        '1.10',
        '2',
      ]);
    });

    test('same base name, different extension is stable', () {
      expect(sortedNatural(['page1.png', 'page1.jpg']), [
        'page1.jpg',
        'page1.png',
      ]);
    });

    test('prefix comes first', () {
      expect(sortedNatural(['page1a', 'page1']), ['page1', 'page1a']);
      expect(sortedNatural(['ab', 'a']), ['a', 'ab']);
    });

    test('huge numbers do not overflow', () {
      expect(sortedNatural(['123456789012345678901234567890', '9']), [
        '9',
        '123456789012345678901234567890',
      ]);
      expect(
        compareNatural('99999999999999999999', '100000000000000000000'),
        -1,
      );
    });

    test('empty strings', () {
      expect(compareNatural('', ''), 0);
      expect(compareNatural('', 'a'), -1);
      expect(compareNatural('1', ''), 1);
    });

    test('is a consistent total order', () {
      final rnd = Random(42);
      const alphabet = [
        '0',
        '1',
        '2',
        '9',
        '0',
        'a',
        'A',
        'b',
        '.',
        '-',
        '_',
        '１',
      ];
      final samples = List.generate(
        300,
        (_) => List.generate(
          rnd.nextInt(6),
          (_) => alphabet[rnd.nextInt(alphabet.length)],
        ).join(),
      );

      for (final x in samples) {
        expect(compareNatural(x, x), 0);
        for (final y in samples.take(60)) {
          final xy = compareNatural(x, y);
          expect(xy, -compareNatural(y, x), reason: '"$x" vs "$y"');
          if (xy == 0) expect(x, y, reason: 'only identical strings tie');
        }
      }

      // Transitivity: a sorted list must be pairwise ordered.
      final sorted = sortedNatural(samples);
      for (var k = 0; k + 1 < sorted.length; k++) {
        for (var m = k + 1; m < sorted.length; m += 17) {
          expect(
            compareNatural(sorted[k], sorted[m]),
            lessThanOrEqualTo(0),
            reason: '"${sorted[k]}" vs "${sorted[m]}"',
          );
        }
      }
    });
  });

  group('comparePaths', () {
    test('folders compare by name, root files first', () {
      expect(
        sortedPaths(['ch10/01.jpg', 'ch2/02.jpg', 'cover.jpg', 'ch2/01.jpg']),
        ['cover.jpg', 'ch2/01.jpg', 'ch2/02.jpg', 'ch10/01.jpg'],
      );
    });

    test('pages of one folder stay together', () {
      expect(sortedPaths(['a/2.jpg', 'a/b/1.jpg', 'a/10.jpg', 'a/b/10.jpg']), [
        'a/2.jpg',
        'a/10.jpg',
        'a/b/1.jpg',
        'a/b/10.jpg',
      ]);
    });

    test('file names use natural order', () {
      expect(sortedPaths(['x/img10.png', 'x/img9.png']), [
        'x/img9.png',
        'x/img10.png',
      ]);
    });
  });
}
