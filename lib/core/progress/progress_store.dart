import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../book/book_source.dart';
import '../layout/page_frames.dart';
import '../layout/view_mode.dart';

/// What we remember about one book (spec §6, decision Q7).
class BookProgress {
  const BookProgress({
    required this.pagePath,
    this.finished = false,
    this.mode,
    this.direction,
    this.singleFirstPage,
    this.updatedAt,
    this.pageIndex,
    this.pageCount,
  });

  /// [PageRef.path] of the first page on screen. Stored by name, so adding
  /// or removing files does not move the reader to a different image.
  final String pagePath;

  /// The last page was on screen. Such a book reopens at the start (Q7).
  final bool finished;

  /// Per-book view settings (null = use the app default).
  final ViewMode? mode;
  final ReadingDirection? direction;
  final bool? singleFirstPage;

  final DateTime? updatedAt;

  /// Index of [pagePath] and the book's page count when saved, for showing
  /// "page 12 / 180" without opening the book. Not used to restore.
  final int? pageIndex;
  final int? pageCount;

  Map<String, Object?> toJson() => {
    'page': pagePath,
    if (finished) 'finished': true,
    if (mode != null) 'mode': mode!.name,
    if (direction != null) 'direction': direction!.name,
    if (singleFirstPage != null) 'cover': singleFirstPage,
    if (updatedAt != null) 'updated': updatedAt!.toUtc().toIso8601String(),
    if (pageIndex != null) 'index': pageIndex,
    if (pageCount != null) 'count': pageCount,
  };

  static BookProgress? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final page = json['page'];
    if (page is! String) return null;
    T? byName<T extends Enum>(List<T> values, Object? name) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return null;
    }

    final updated = json['updated'];
    return BookProgress(
      pagePath: page,
      finished: json['finished'] == true,
      mode: byName(ViewMode.values, json['mode']),
      direction: byName(ReadingDirection.values, json['direction']),
      singleFirstPage: json['cover'] is bool ? json['cover'] as bool : null,
      updatedAt: updated is String ? DateTime.tryParse(updated) : null,
      pageIndex: json['index'] is int ? json['index'] as int : null,
      pageCount: json['count'] is int ? json['count'] as int : null,
    );
  }
}

/// Index of the page to open [pages] at (Q7: a finished book starts over;
/// a page that no longer exists falls back to the first page).
int startPageIndex(BookProgress? progress, List<PageRef> pages) {
  if (progress == null || progress.finished) return 0;
  final i = pages.indexWhere((p) => p.path == progress.pagePath);
  return i < 0 ? 0 : i;
}

/// Reading progress of all books, kept in one JSON file.
///
/// Keys are normalized absolute book paths. Writes are debounced and atomic
/// (temp file + rename), so a crash never leaves a half-written file.
class ProgressStore {
  ProgressStore._(this.file, this._books, this.saveDelay, this.maxBooks);

  static const _version = 1;

  /// Loads [file]; a missing or unreadable file starts empty.
  static Future<ProgressStore> load(
    File file, {
    Duration saveDelay = const Duration(seconds: 1),
    int maxBooks = 5000,
  }) async {
    final books = <String, BookProgress>{};
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is Map<String, Object?> &&
          json['books'] is Map<String, Object?>) {
        for (final MapEntry(:key, :value)
            in (json['books']! as Map<String, Object?>).entries) {
          final p = BookProgress.fromJson(value);
          if (p != null) books[key] = p;
        }
      }
    } on FileSystemException {
      // first run
    } on FormatException {
      // corrupt file: start over rather than refuse to run
    }
    return ProgressStore._(file, books, saveDelay, maxBooks);
  }

  final File file;
  final Duration saveDelay;
  final int maxBooks;
  final Map<String, BookProgress> _books;
  Timer? _saveTimer;
  Future<void>? _writing;

  BookProgress? operator [](String bookPath) => _books[bookPath];

  int get length => _books.length;

  /// Records [progress] for [bookPath] and schedules a save.
  void update(String bookPath, BookProgress progress) {
    _books.remove(bookPath); // re-insert so the map stays in recency order
    _books[bookPath] = BookProgress(
      pagePath: progress.pagePath,
      finished: progress.finished,
      mode: progress.mode,
      direction: progress.direction,
      singleFirstPage: progress.singleFirstPage,
      updatedAt: progress.updatedAt ?? DateTime.now(),
      pageIndex: progress.pageIndex,
      pageCount: progress.pageCount,
    );
    while (_books.length > maxBooks) {
      _books.remove(_books.keys.first); // oldest
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () => unawaited(flush()));
  }

  /// Writes pending changes now (call on app exit / book close).
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    // Serialize writes; the latest state is written last.
    final previous = _writing;
    final next = () async {
      await previous;
      await _write();
    }();
    _writing = next;
    await next;
  }

  Future<void> _write() async {
    final json = jsonEncode({
      'version': _version,
      'books': {for (final e in _books.entries) e.key: e.value.toJson()},
    });
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(file.path);
  }
}
