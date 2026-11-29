import 'dart:async';

import 'package:image_viewer/core/preload/page_loader.dart';
import 'package:test/test.dart';

/// A loaded page in tests: tracks whether it was released.
class Item {
  Item(this.index, [this.cost = 1]);
  final int index;
  final int cost;
  bool released = false;
}

/// Loads complete only when the test says so.
class ManualLoads {
  final pending = <int, Completer<Item>>{};
  final started = <int>[];
  final costs = <int, int>{};

  Future<Item> load(int index) {
    started.add(index);
    return (pending[index] = Completer<Item>()).future;
  }

  Future<void> finish(int index) async {
    pending.remove(index)!.complete(Item(index, costs[index] ?? 1));
    await pumpEventQueue();
  }

  Future<void> fail(int index) async {
    pending.remove(index)!.completeError(StateError('bad page $index'));
    await pumpEventQueue();
  }
}

void main() {
  group('preloadOrder', () {
    test('single page, reading forward', () {
      expect(preloadOrder(visible: [5], pageCount: 100), [5, 6, 4, 7, 8, 9, 3]);
    });

    test('two-page spread: one frame each way first', () {
      expect(preloadOrder(visible: [4, 5], pageCount: 100), [
        4,
        5,
        6,
        7,
        3,
        2,
        8,
        9,
      ]);
    });

    test('reading backward swaps the sides', () {
      expect(preloadOrder(visible: [5], pageCount: 100, travel: -1), [
        5,
        4,
        6,
        3,
        2,
        1,
        7,
      ]);
    });

    test('stops at the ends of the book', () {
      expect(preloadOrder(visible: [0], pageCount: 3), [0, 1, 2]);
      expect(preloadOrder(visible: [2], pageCount: 3), [2, 1, 0]);
    });

    test('wraps around when looping', () {
      expect(preloadOrder(visible: [9], pageCount: 10, wrap: true, behind: 1), [
        9,
        0,
        8,
        1,
        2,
        3,
      ]);
    });

    test('custom window sizes and tiny books', () {
      expect(preloadOrder(visible: [5], pageCount: 100, ahead: 1, behind: 0), [
        5,
        6,
      ]);
      expect(preloadOrder(visible: [0], pageCount: 1, wrap: true), [0]);
      expect(preloadOrder(visible: const [], pageCount: 10), isEmpty);
    });
  });

  group('PageLoader', () {
    late ManualLoads loads;
    late List<Item> released;
    late PageLoader<Item> loader;

    PageLoader<Item> make({int concurrency = 2, int? maxCost}) =>
        PageLoader<Item>(
          load: loads.load,
          release: (item) {
            item.released = true;
            released.add(item);
          },
          concurrency: concurrency,
          costOf: (item) => item.cost,
          maxCost: maxCost,
        );

    setUp(() {
      loads = ManualLoads();
      released = [];
      loader = make();
    });

    test('loads in plan order, limited concurrency', () async {
      loader.setPlan([5, 6, 4, 7]);
      expect(loads.started, [5, 6]);
      await loads.finish(5);
      expect(loads.started, [5, 6, 4]);
      expect(loader[5]!.index, 5);
      await loads.finish(6);
      await loads.finish(4);
      expect(loads.started, [5, 6, 4, 7]);
    });

    test('pages leaving the window are released immediately', () async {
      loader.setPlan([1, 2]);
      await loads.finish(1);
      await loads.finish(2);
      final page1 = loader[1]!;
      loader.setPlan([2, 3]);
      expect(page1.released, isTrue);
      expect(loader[1], isNull);
      expect(loader[2]!.released, isFalse);
    });

    test(
      'a load that finishes after it is no longer wanted is released',
      () async {
        loader.setPlan([1, 2]);
        loader.setPlan([10, 11]); // user jumped far away
        await loads.finish(1);
        expect(released.map((e) => e.index), [1]);
        expect(loader[1], isNull);
      },
    );

    test('stale loads do not delay the new current page', () async {
      loader = make(concurrency: 1);
      loader.setPlan([1]);
      expect(loads.started, [1]);
      loader.setPlan([50]); // 1 is still loading, but no longer wanted
      expect(loads.started, [1, 50]);
    });

    test(
      'failures are recorded, kept out of the queue, and can be retried',
      () async {
        final changed = <int>[];
        loader.onChanged = changed.add;
        loader.setPlan([1, 2, 3]);
        await loads.fail(1);
        expect(loader.errorOf(1), isA<StateError>());
        expect(changed, [1]);
        expect(loads.started, [1, 2, 3]);
        loader.retry(1);
        expect(loads.started.where((i) => i == 1).length, 1); // 2 slots busy
        await loads.finish(2);
        expect(loads.started.where((i) => i == 1).length, 2);
      },
    );

    test('errors are forgotten when the page leaves the window', () async {
      loader.setPlan([1]);
      await loads.fail(1);
      loader.setPlan([2]);
      expect(loader.errorOf(1), isNull);
    });

    test('maxCost drops the farthest pages, never the visible ones', () async {
      loads.costs.addAll({0: 5, 1: 4, 2: 4, 3: 4});
      loader = make(concurrency: 4, maxCost: 10);
      loader.setPlan([0, 1, 2, 3], keep: 1);
      await loads.finish(0);
      await loads.finish(1);
      expect(loader.totalCost, 9);
      await loads.finish(2); // 13 > 10: the farthest loaded (2) goes
      expect(loader[2], isNull);
      expect(loader.totalCost, 9);
      await loads.finish(3); // not wanted any more after 2 was dropped
      expect(loader[3], isNull);
      expect(
        loads.started.where((i) => i == 2).length,
        1,
        reason: 'no reload loop',
      );
    });

    test('a visible page is kept even if it alone is over budget', () async {
      loads.costs[0] = 100;
      loader = make(maxCost: 10);
      loader.setPlan([0, 1], keep: 1);
      await loads.finish(0);
      expect(loader[0], isNotNull);
    });

    test('dispose releases everything', () async {
      loader.setPlan([1, 2]);
      await loads.finish(1);
      loader.dispose();
      expect(released.map((e) => e.index), [1]);
      await loads.finish(2); // still in flight at dispose
      expect(released.map((e) => e.index), [1, 2]);
    });
  });
}
