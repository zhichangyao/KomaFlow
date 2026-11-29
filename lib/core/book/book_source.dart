import 'dart:typed_data';

enum BookKind { folder, archive }

/// One page of a book.
class PageRef {
  const PageRef(this.path);

  /// Path relative to the book root, always `/`-separated. This is also the
  /// key used to remember reading progress (spec §6: by name, not by index).
  final String path;

  /// Last path segment, for display.
  String get name {
    final i = path.lastIndexOf('/');
    return i < 0 ? path : path.substring(i + 1);
  }

  @override
  String toString() => 'PageRef($path)';
}

/// An opened book: a folder or an archive, with its pages already sorted.
abstract class BookSource {
  /// Absolute path of the folder or archive file. Identifies the book.
  String get path;

  BookKind get kind;

  /// Pages in reading order (natural sort, folder by folder).
  List<PageRef> get pages;

  /// Reads the encoded bytes of page [index]. Heavy work (decompression)
  /// happens off the calling isolate.
  Future<Uint8List> readPage(int index);

  /// The page's file on disk, if it is a plain file (folder books), so a
  /// native decoder can read it directly. `null` for archive entries.
  String? filePathOf(int index);

  /// Releases file handles / worker isolates. Further reads fail.
  Future<void> close();
}

class BookOpenException implements Exception {
  BookOpenException(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => 'BookOpenException($path): $message';
}

/// The folder or archive exists but contains no pages we can show.
class NoPagesException extends BookOpenException {
  NoPagesException(String path) : super(path, 'no images found');
}
