import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../reader_controller.dart';
import '../widgets/page_image_view.dart';

/// Single / double page view: shows the session's current frame, scaled to
/// fit, with the two pages of a spread brought to the same height (NeeView's
/// UniformHeight, spec §3.5).
///
/// Input: tap or click the left / right third to turn pages (the middle
/// third calls [onCenterTap]), swipe left / right, mouse wheel or trackpad.
class PagedView extends StatefulWidget {
  const PagedView({
    super.key,
    required this.controller,
    required this.onCenterTap,
  });

  final ReaderController controller;
  final VoidCallback onCenterTap;

  @override
  State<PagedView> createState() => _PagedViewState();
}

class _PagedViewState extends State<PagedView> {
  ReaderController get _c => widget.controller;

  // Wheel / trackpad: one page per gesture, not one per event.
  double _scrollAccum = 0;
  DateTime _lastWheelTurn = DateTime.fromMillisecondsSinceEpoch(0);
  bool _panTurned = false;
  Offset _panAccum = Offset.zero;

  static const _wheelThreshold = 60.0;
  static const _wheelCooldown = Duration(milliseconds: 250);
  static const _panThreshold = 80.0;

  void _side({required bool left}) => _c.session.screenSide(left: left);

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final now = DateTime.now();
    _scrollAccum += e.scrollDelta.dy;
    if (_scrollAccum.abs() < _wheelThreshold ||
        now.difference(_lastWheelTurn) < _wheelCooldown) {
      return;
    }
    // Down = forward in reading order, whatever the direction.
    _scrollAccum > 0 ? _c.session.next() : _c.session.previous();
    _scrollAccum = 0;
    _lastWheelTurn = now;
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    if (_panTurned) return;
    _panAccum = e.pan;
    if (_panAccum.distance < _panThreshold) return;
    _panTurned = true;
    if (_panAccum.dx.abs() > _panAccum.dy.abs()) {
      // Two-finger swipe: content follows the fingers, like a page turn.
      _side(left: _panAccum.dx > 0);
    } else {
      _panAccum.dy < 0 ? _c.session.next() : _c.session.previous();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      onPointerPanZoomStart: (_) {
        _panTurned = false;
        _panAccum = Offset.zero;
      },
      onPointerPanZoomUpdate: _onPanZoomUpdate,
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final x = d.localPosition.dx / box.maxWidth;
            if (x < 1 / 3) {
              _side(left: true);
            } else if (x > 2 / 3) {
              _side(left: false);
            } else {
              widget.onCenterTap();
            }
          },
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() < 250) return;
            // Swiping left (v < 0) reveals what is on the right.
            _side(left: v > 0);
          },
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => _frame(box.biggest),
          ),
        ),
      ),
    );
  }

  Widget _frame(Size viewport) {
    final session = _c.session;
    final frame = session.frame;
    if (frame == null) return const SizedBox.expand();

    final order = frame.screenOrder(session.direction);
    // Unknown sizes use a typical manga page ratio until the header arrives.
    final aspects = [for (final i in order) _c.aspectRatioOf(i) ?? 0.7];
    final total = aspects.fold(0.0, (a, b) => a + b);
    final height = math.min(viewport.height, viewport.width / total);

    final pages = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var k = 0; k < order.length; k++)
          SizedBox(
            width: aspects[k] * height,
            height: height,
            child: _page(order[k]),
          ),
      ],
    );

    final key = ValueKey((frame.first, frame.last, session.book?.path));
    return AnimatedSwitcher(
      duration: _c.settings.fadeTransition
          ? const Duration(milliseconds: 250)
          : Duration.zero,
      // Crossfade: the new frame fades in on top while the old one stays
      // fully opaque underneath. (The default fades both, so halfway the
      // black background shows through and the picture looks dimmed.) A new
      // closure each build makes AnimatedSwitcher re-wrap the outgoing frame
      // with it, so the old frame is no longer faded out.
      transitionBuilder: (child, animation) => child.key == key
          ? FadeTransition(opacity: animation, child: child)
          : child,
      child: SizedBox.expand(
        key: key,
        child: Center(child: pages),
      ),
    );
  }

  Widget _page(int index) {
    final image = _c.imageFor(index);
    if (image != null) {
      return PageImageView(key: ValueKey(index), page: image);
    }
    final error = _c.errorOf(index);
    return PagePlaceholder(
      error: error,
      onRetry: error == null ? null : () => _c.retry(index),
    );
  }
}
