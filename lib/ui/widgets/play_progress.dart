import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/layout/view_mode.dart';
import '../../core/reader/reader_session.dart';

/// A thin line along the bottom edge showing how much of the current page's
/// time has passed during auto-play. Only ticks while playing.
class PlayProgressLine extends StatefulWidget {
  const PlayProgressLine({super.key, required this.session});

  final ReaderSession session;

  @override
  State<PlayProgressLine> createState() => _PlayProgressLineState();
}

class _PlayProgressLineState extends State<PlayProgressLine>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() {}));

  bool get _active =>
      widget.session.autoPlay.isPlaying &&
      widget.session.mode != ViewMode.webtoon;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (_active && !_ticker.isActive) {
      _ticker.start();
    } else if (!_active && _ticker.isActive) {
      _ticker.stop();
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_sync);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return const SizedBox.shrink();
    return LinearProgressIndicator(
      value: widget.session.autoPlay.progress,
      minHeight: 2,
      backgroundColor: Colors.transparent,
      color: Colors.white38,
    );
  }
}
