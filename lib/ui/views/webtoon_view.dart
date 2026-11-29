import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/reader/reader_session.dart';
import '../reader_controller.dart';
import '../widgets/page_image_view.dart';

/// Webtoon mode: all pages in one vertical strip, fitted to the window width
/// (at most [webtoonMaxWidth] unless the user chose the full width, Q13),
/// scrolled automatically at the session's speed (decisions Q3, Q8).
///
/// The strip is a two-way list anchored on a page: pages before the anchor
/// grow upwards, so a page whose real height arrives late never pushes the
/// content you are looking at.
class WebtoonView extends StatefulWidget {
  const WebtoonView({
    super.key,
    required this.controller,
    required this.onCenterTap,
  });

  final ReaderController controller;
  final VoidCallback onCenterTap;

  @override
  State<WebtoonView> createState() => _WebtoonViewState();
}

class _WebtoonViewState extends State<WebtoonView>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _items = <int, BuildContext>{};
  late final Ticker _ticker = createTicker(_onTick);

  late int _anchor;
  Key _centerKey = UniqueKey();
  int _jumpToken = -1;
  bool _visibleScheduled = false;
  Timer? _wheelRelease;
  int _pointersDown = 0;
  double? _lastWidth;

  ReaderController get _c => widget.controller;
  ReaderSession get _session => _c.session;

  @override
  void initState() {
    super.initState();
    _anchor = _session.frame?.first ?? 0;
    _jumpToken = _session.jumpToken;
    _scroll.addListener(_scheduleVisibleUpdate);
    _c.addListener(_onChanged);
    _syncTicker();
  }

  @override
  void dispose() {
    _c.removeListener(_onChanged);
    _session.autoScroll.release();
    _wheelRelease?.cancel();
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (_session.jumpToken != _jumpToken) {
      // Keys, loop, new book: show the requested page at the top.
      _jumpToken = _session.jumpToken;
      setState(() {
        _anchor = _session.frame?.first ?? 0;
        _centerKey = UniqueKey();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
        _scheduleVisibleUpdate();
      });
    } else {
      setState(() {});
    }
    _syncTicker();
  }

  // ------------------------------------------------------------ auto-scroll

  void _syncTicker() {
    final run = _session.autoScroll.isPlaying;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (!_scroll.hasClients) return;
    final dy = _session.autoScroll.advance(elapsed);
    if (dy <= 0) return;
    final pos = _scroll.position;
    final target = math.min(pos.pixels + dy, pos.maxScrollExtent);
    if (target > pos.pixels) {
      pos.jumpTo(target);
    } else if (_lastPageVisible()) {
      unawaited(_session.webtoonReachedEnd());
    }
  }

  // Q8: the user's hand wins; auto-scroll resumes at the same speed after.
  void _hold() => _session.autoScroll.hold();

  void _release() {
    if (_pointersDown == 0) _session.autoScroll.release();
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    _hold();
    _wheelRelease?.cancel();
    _wheelRelease = Timer(const Duration(milliseconds: 400), _release);
  }

  // ------------------------------------------------------- visible pages

  void _scheduleVisibleUpdate() {
    if (_visibleScheduled) return;
    _visibleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleScheduled = false;
      if (mounted) _updateVisible();
    });
  }

  void _updateVisible() {
    final viewport =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.hasSize) return;
    final height = viewport.size.height;
    final visible = <int>[];
    for (final MapEntry(key: index, value: ctx) in _items.entries) {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top < height && top + box.size.height > 0) visible.add(index);
    }
    visible.sort();
    if (visible.isNotEmpty) _session.webtoonVisible(visible);
  }

  bool _lastPageVisible() =>
      _session.visiblePages.contains(_session.pageCount - 1);

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final count = _session.pageCount;
    if (count == 0) return const SizedBox.expand();
    _anchor = _anchor.clamp(0, count - 1);

    return Listener(
      onPointerDown: (_) {
        _pointersDown++;
        _hold();
      },
      onPointerUp: (_) {
        _pointersDown = math.max(0, _pointersDown - 1);
        _release();
      },
      onPointerCancel: (_) {
        _pointersDown = math.max(0, _pointersDown - 1);
        _release();
      },
      onPointerSignal: _onPointerSignal,
      onPointerPanZoomStart: (_) => _hold(),
      onPointerPanZoomEnd: (_) => _release(),
      child: GestureDetector(
        onTap: widget.onCenterTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = _c.webtoonWidth(box.maxWidth);
            _keepPositionOnResize(width);
            return KeyedSubtree(
              key: _viewportKey,
              child: CustomScrollView(
                controller: _scroll,
                center: _centerKey,
                slivers: [
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _item(_anchor - 1 - i, width),
                      childCount: _anchor,
                    ),
                  ),
                  SliverList(
                    key: _centerKey,
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _item(_anchor + i, width),
                      childCount: count - _anchor,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The strip got wider or narrower (Q13 toggle, window resize): every
  /// page's height changes by the same factor, so scaling the offset keeps
  /// the same line of the comic at the top of the screen. Runs during
  /// layout, before the viewport lays out with the new heights.
  void _keepPositionOnResize(double width) {
    final last = _lastWidth;
    _lastWidth = width;
    if (last == null || last == width || last <= 0 || !_scroll.hasClients) {
      return;
    }
    final pos = _scroll.position;
    pos.correctPixels(pos.pixels * width / last);
  }

  Widget _item(int index, double width) {
    final aspect = _c.aspectRatioOf(index) ?? _typicalAspect();
    final image = _c.imageFor(index);
    final error = _c.errorOf(index);
    return _TrackedItem(
      key: ValueKey(index),
      index: index,
      items: _items,
      onLayout: _scheduleVisibleUpdate,
      child: Center(
        child: SizedBox(
          width: width,
          height: width / aspect,
          child: image != null
              ? PageImageView(page: image, fit: BoxFit.fill)
              : PagePlaceholder(
                  error: error,
                  onRetry: error == null ? null : () => _c.retry(index),
                ),
        ),
      ),
    );
  }

  /// Placeholder ratio for pages whose size is not known yet: the first
  /// known page of the book, else a common webtoon-ish ratio.
  double _typicalAspect() {
    for (var i = 0; i < _session.pageCount && i < 50; i++) {
      final a = _session.sizeOf(i)?.aspectRatio;
      if (a != null) return a;
    }
    return 0.5;
  }
}

/// Registers its context while mounted, so the strip can tell which pages
/// are on screen.
class _TrackedItem extends StatefulWidget {
  const _TrackedItem({
    super.key,
    required this.index,
    required this.items,
    required this.onLayout,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> items;
  final VoidCallback onLayout;
  final Widget child;

  @override
  State<_TrackedItem> createState() => _TrackedItemState();
}

class _TrackedItemState extends State<_TrackedItem> {
  @override
  void initState() {
    super.initState();
    widget.items[widget.index] = context;
    widget.onLayout();
  }

  @override
  void dispose() {
    if (identical(widget.items[widget.index], context)) {
      widget.items.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
