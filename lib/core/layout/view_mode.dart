import 'page_frames.dart';

/// How a book is shown. Remembered per book.
enum ViewMode {
  /// One page at a time.
  single,

  /// Two pages side by side (spreads).
  double,

  /// One continuous vertical strip (webtoon / long images).
  webtoon;

  /// The frame layout used for paging. Webtoon pages are tracked one by one.
  PageMode get pageMode =>
      this == ViewMode.double ? PageMode.double : PageMode.single;
}
