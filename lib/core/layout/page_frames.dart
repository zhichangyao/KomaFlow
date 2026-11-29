/// Single / double page "frames" (spec §3, decisions Q5 and Q10).
///
/// A frame is what is on screen at once: one page, or two pages side by side.
/// Like NeeView, frames are built on demand from a position and a direction,
/// so in double-page mode the pairing of an odd book depends on where you
/// came from (forward from the start: [0,1] [2,3] [4]; backward from the
/// end: [3,4] [1,2] [0]).
library;

enum ReadingDirection {
  leftToRight,
  rightToLeft;

  ReadingDirection get flipped =>
      this == leftToRight ? rightToLeft : leftToRight;
}

enum PageMode { single, double }

class FrameOptions {
  const FrameOptions({
    this.mode = PageMode.single,
    this.singleFirstPage = false,
    this.wideAlone = true,
  });

  final PageMode mode;

  /// Double mode: the first page (cover) is shown alone. Default off (Q10).
  final bool singleFirstPage;

  /// Double mode: a wide page takes a frame alone (NeeView's
  /// IsSupportedWidePage, default on).
  final bool wideAlone;

  FrameOptions copyWith({
    PageMode? mode,
    bool? singleFirstPage,
    bool? wideAlone,
  }) => FrameOptions(
    mode: mode ?? this.mode,
    singleFirstPage: singleFirstPage ?? this.singleFirstPage,
    wideAlone: wideAlone ?? this.wideAlone,
  );

  @override
  bool operator ==(Object other) =>
      other is FrameOptions &&
      other.mode == mode &&
      other.singleFirstPage == singleFirstPage &&
      other.wideAlone == wideAlone;

  @override
  int get hashCode => Object.hash(mode, singleFirstPage, wideAlone);
}

/// One or two consecutive pages shown together.
class PageFrame {
  const PageFrame._(this.first, this.last, this.anchor, this.builtForward);

  /// Lowest and highest page index in the frame (equal for a single page).
  final int first;
  final int last;

  /// The page the frame was built from, and in which direction. Rebuilding
  /// from these (e.g. after a page's size became known) keeps the user where
  /// they are.
  final int anchor;
  final bool builtForward;

  bool get isSpread => last > first;

  List<int> get indices => isSpread ? [first, last] : [first];

  bool contains(int index) => index >= first && index <= last;

  /// Page indices from the left of the screen to the right.
  /// Right-to-left books put the lower page number on the right.
  List<int> screenOrder(ReadingDirection direction) =>
      direction == ReadingDirection.rightToLeft
      ? indices.reversed.toList()
      : indices;

  @override
  bool operator ==(Object other) =>
      other is PageFrame && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);

  @override
  String toString() =>
      isSpread ? 'PageFrame[$first,$last]' : 'PageFrame[$first]';
}

/// Whether page [index] is wide; `null` while its size is still unknown
/// (treated as not wide, the frame is rebuilt when the size arrives).
typedef IsWidePage = bool? Function(int index);

class FrameBuilder {
  FrameBuilder({
    required this.pageCount,
    required this.options,
    required this.isWide,
  }) : assert(pageCount > 0);

  final int pageCount;
  final FrameOptions options;
  final IsWidePage isWide;

  bool _wide(int i) => options.wideAlone && (isWide(i) ?? false);

  /// The frame containing [index], built going forward ([forward] = true:
  /// [index, index+1]) or backward ([index-1, index]).
  PageFrame frameAt(int index, {bool forward = true}) {
    index = index.clamp(0, pageCount - 1);
    PageFrame single() => PageFrame._(index, index, index, forward);

    if (options.mode == PageMode.single) return single();

    // NeeView's rules, in order (spec §3.1).
    if (_wide(index)) return single();
    final other = forward ? index + 1 : index - 1;
    if (other < 0 || other >= pageCount) return single();
    if (_wide(other)) return single();
    if (options.singleFirstPage && (index == 0 || other == 0)) return single();

    return forward
        ? PageFrame._(index, other, index, true)
        : PageFrame._(other, index, index, false);
  }

  /// First frame of the book.
  PageFrame firstFrame() => frameAt(0);

  /// Last frame of the book (built backward, like NeeView's LastPage).
  PageFrame lastFrame() => frameAt(pageCount - 1, forward: false);

  /// The next frame in reading order, or `null` at the end of the book.
  PageFrame? next(PageFrame f) =>
      f.last + 1 < pageCount ? frameAt(f.last + 1) : null;

  /// The previous frame in reading order, or `null` at the start.
  PageFrame? previous(PageFrame f) =>
      f.first > 0 ? frameAt(f.first - 1, forward: false) : null;

  /// Moves by exactly one page (Shift+arrow, NeeView's NextOnePage /
  /// PrevOnePage): in double mode [2,3] becomes [3,4] or [1,2].
  /// Returns `null` at either end.
  PageFrame? shiftOne(PageFrame f, int step) {
    if (options.mode == PageMode.single) {
      return step > 0 ? next(f) : previous(f);
    }
    final start = f.first + (step > 0 ? 1 : -1);
    if (start < 0 || start >= pageCount) return null;
    final frame = frameAt(start);
    return frame == f ? null : frame;
  }

  /// [f] rebuilt with current options / page sizes, from the same anchor.
  PageFrame rebuild(PageFrame f) => frameAt(f.anchor, forward: f.builtForward);
}

/// What a left / right arrow (or tap zone, or swipe) means for a book read in
/// [direction] (decision Q5: arrows follow the screen, so in a right-to-left
/// book ← is the next page). Returns +1 for next, -1 for previous.
int stepForScreenSide({
  required bool left,
  required ReadingDirection direction,
}) {
  final towardsEnd = direction == ReadingDirection.leftToRight ? !left : left;
  return towardsEnd ? 1 : -1;
}
