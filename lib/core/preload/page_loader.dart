import 'dart:async';

/// The order in which to load pages around the ones on screen (spec §5.2,
/// §8.2): the visible pages, the next frame, the previous frame, the rest
/// ahead, the rest behind. [travel] is +1 when moving towards the end of the
/// book, -1 when moving back. With [wrap] (loop at the end) the window wraps
/// around the book.
List<int> preloadOrder({
  required List<int> visible,
  required int pageCount,
  int travel = 1,
  int ahead = 4,
  int behind = 2,
  bool wrap = false,
}) {
  if (visible.isEmpty || pageCount <= 0) return const [];
  final first = visible.reduce((a, b) => a < b ? a : b);
  final last = visible.reduce((a, b) => a > b ? a : b);
  final frameSize = visible.length;

  int? at(int i) {
    if (i >= 0 && i < pageCount) return i;
    return wrap ? i % pageCount : null;
  }

  List<int> side(int from, int step, int count) => [
    for (var k = 1; k <= count; k++) ?at(from + step * k),
  ];

  final forward = travel >= 0;
  final aheadPages = forward ? side(last, 1, ahead) : side(first, -1, ahead);
  final behindPages = forward ? side(first, -1, behind) : side(last, 1, behind);

  final order = <int>{
    ...visible,
    ...aheadPages.take(frameSize),
    ...behindPages.take(frameSize),
    ...aheadPages.skip(frameSize),
    ...behindPages.skip(frameSize),
  };
  return order.toList();
}

/// Loads pages in a given priority order and keeps only those in the current
/// window, releasing everything else immediately (unlike NeeView, which keeps
/// pages until a memory budget is hit, spec §8.1).
///
/// * At most [concurrency] wanted pages load at once, in plan order, so the
///   visible pages always go first.
/// * Loads cannot be aborted midway, but a page that is no longer wanted when
///   it finishes is released right away, and such stale loads do not count
///   towards [concurrency], so they never delay the current page.
/// * With [maxCost], loaded pages beyond the first [keep] plan entries are
///   dropped farthest-first once the total cost exceeds it.
class PageLoader<T> {
  PageLoader({
    required this.load,
    required this.release,
    this.concurrency = 2,
    this.costOf,
    this.maxCost,
  }) : assert(concurrency > 0);

  final Future<T> Function(int index) load;
  final void Function(T value) release;
  final int concurrency;
  final int Function(T value)? costOf;
  final int? maxCost;

  /// Called after a page finished loading (or failed) and is still wanted.
  void Function(int index)? onChanged;

  final _ready = <int, T>{};
  final _errors = <int, Object>{};
  final _inFlight = <int>{};
  List<int> _plan = const [];
  Map<int, int> _rank = const {}; // index -> position in plan
  int _keep = 1;
  bool _disposed = false;

  /// Pages dropped for cost in the current plan. Not reloaded until the plan
  /// changes, otherwise they would load and be dropped again forever.
  final _droppedForCost = <int>{};

  T? operator [](int index) => _ready[index];

  Object? errorOf(int index) => _errors[index];

  bool isLoading(int index) => _inFlight.contains(index);

  Iterable<int> get loadedIndices => _ready.keys;

  int get totalCost =>
      costOf == null ? 0 : _ready.values.fold(0, (sum, v) => sum + costOf!(v));

  /// Sets the window. [order] is the priority order (see [preloadOrder]);
  /// the first [keep] entries (the visible pages) are never dropped for cost.
  void setPlan(List<int> order, {int keep = 1}) {
    if (_disposed) return;
    _plan = List.unmodifiable(order);
    _rank = {for (var i = 0; i < order.length; i++) order[i]: i};
    _keep = keep;
    _droppedForCost.clear();
    for (final index in _ready.keys.toList()) {
      if (!_rank.containsKey(index)) release(_ready.remove(index) as T);
    }
    _errors.removeWhere((index, _) => !_rank.containsKey(index));
    _enforceCost();
    _pump();
  }

  /// Tries a failed page again.
  void retry(int index) {
    if (_errors.remove(index) != null) _pump();
  }

  /// Releases every loaded page and forgets the plan.
  void clear() => setPlan(const []);

  void dispose() {
    clear();
    _disposed = true;
    onChanged = null;
  }

  bool _overBudget() =>
      maxCost != null && costOf != null && totalCost >= maxCost!;

  void _pump() {
    if (_disposed) return;
    var active = _inFlight.where(_rank.containsKey).length;
    for (var pos = 0; pos < _plan.length && active < concurrency; pos++) {
      final index = _plan[pos];
      // Everything after a page dropped for cost is farther away still.
      if (_droppedForCost.contains(index)) break;
      if (_ready.containsKey(index) ||
          _inFlight.contains(index) ||
          _errors.containsKey(index)) {
        continue;
      }
      if (pos >= _keep && _overBudget()) break;
      active++;
      unawaited(_start(index));
    }
  }

  Future<void> _start(int index) async {
    _inFlight.add(index);
    try {
      final value = await load(index);
      if (_disposed || !_rank.containsKey(index)) {
        release(value);
      } else {
        _ready[index] = value;
        _enforceCost();
      }
    } catch (e) {
      if (!_disposed && _rank.containsKey(index)) _errors[index] = e;
    } finally {
      _inFlight.remove(index);
    }
    if (!_disposed && _rank.containsKey(index)) onChanged?.call(index);
    _pump();
  }

  void _enforceCost() {
    if (maxCost == null || costOf == null) return;
    while (totalCost > maxCost!) {
      // Drop the loaded page farthest down the plan, never the visible ones.
      int? victim;
      for (final index in _ready.keys) {
        final r = _rank[index]!;
        if (r < _keep) continue;
        if (victim == null || r > _rank[victim]!) victim = index;
      }
      if (victim == null) return;
      release(_ready.remove(victim) as T);
      _droppedForCost.add(victim);
    }
  }
}
