import 'dart:convert';
import 'dart:io';

import '../layout/page_frames.dart';
import '../layout/view_mode.dart';
import '../playback/playback_settings.dart';

/// App-wide preferences (not per book).
class AppSettings {
  const AppSettings({
    this.endAction = EndAction.stop,
    this.interval = PageInterval.initial,
    this.scrollSpeed = ScrollSpeed.initial,
    this.preloadAhead = 4,
    this.preloadBehind = 2,
    this.defaultMode = ViewMode.single,
    this.direction = ReadingDirection.leftToRight,
    this.fadeTransition = false,
    this.webtoonFillWidth = false,
  });

  static const maxPreload = 10;

  final EndAction endAction; // Q4
  final Duration interval; // Q2
  final double scrollSpeed; // Q3
  final int preloadAhead; // spec §8.2
  final int preloadBehind;
  final ViewMode defaultMode;

  /// Reading direction of every book (Q6; not remembered per book).
  final ReadingDirection direction;
  final bool fadeTransition; // Q9

  /// Webtoon strip as wide as the window instead of at most 1000 (Q13).
  final bool webtoonFillWidth;

  AppSettings copyWith({
    EndAction? endAction,
    Duration? interval,
    double? scrollSpeed,
    int? preloadAhead,
    int? preloadBehind,
    ViewMode? defaultMode,
    ReadingDirection? direction,
    bool? fadeTransition,
    bool? webtoonFillWidth,
  }) => AppSettings(
    endAction: endAction ?? this.endAction,
    interval: PageInterval.clamp(interval ?? this.interval),
    scrollSpeed: ScrollSpeed.clamp(scrollSpeed ?? this.scrollSpeed),
    preloadAhead: (preloadAhead ?? this.preloadAhead).clamp(1, maxPreload),
    preloadBehind: (preloadBehind ?? this.preloadBehind).clamp(0, maxPreload),
    defaultMode: defaultMode ?? this.defaultMode,
    direction: direction ?? this.direction,
    fadeTransition: fadeTransition ?? this.fadeTransition,
    webtoonFillWidth: webtoonFillWidth ?? this.webtoonFillWidth,
  );

  Map<String, Object?> toJson() => {
    'endAction': endAction.name,
    'intervalMs': interval.inMilliseconds,
    'scrollSpeed': scrollSpeed,
    'preloadAhead': preloadAhead,
    'preloadBehind': preloadBehind,
    'defaultMode': defaultMode.name,
    'direction': direction.name,
    'fadeTransition': fadeTransition,
    'webtoonFillWidth': webtoonFillWidth,
  };

  /// Unknown or invalid values fall back to the defaults.
  factory AppSettings.fromJson(Object? json) {
    const d = AppSettings();
    if (json is! Map<String, Object?>) return d;
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return d.copyWith(
      endAction: pick(EndAction.values, json['endAction'], d.endAction),
      interval: switch (asInt(json['intervalMs'])) {
        final ms? => Duration(milliseconds: ms),
        null => null,
      },
      scrollSpeed: (json['scrollSpeed'] as num?)?.toDouble(),
      preloadAhead: asInt(json['preloadAhead']),
      preloadBehind: asInt(json['preloadBehind']),
      defaultMode: pick(ViewMode.values, json['defaultMode'], d.defaultMode),
      direction: pick(
        ReadingDirection.values,
        // Older settings files: the default for new books.
        json['direction'] ?? json['defaultDirection'],
        d.direction,
      ),
      fadeTransition: json['fadeTransition'] is bool
          ? json['fadeTransition'] as bool
          : null,
      webtoonFillWidth: json['webtoonFillWidth'] is bool
          ? json['webtoonFillWidth'] as bool
          : null,
    );
  }

  /// Reads [file]; missing or corrupt files give the defaults.
  static Future<AppSettings> load(File file) async {
    try {
      return AppSettings.fromJson(jsonDecode(await file.readAsString()));
    } on FileSystemException {
      return const AppSettings();
    } on FormatException {
      return const AppSettings();
    }
  }

  /// Writes atomically (temp file + rename).
  Future<void> save(File file) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
