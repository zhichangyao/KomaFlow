import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../sort/natural_sort.dart';
import 'book_source.dart';
import 'folder_book.dart';
import 'image_formats.dart';
import 'zip_book.dart';

/// How deep [openBook] looks for a first volume inside a folder without
/// images ("Series/Vol 1/Chapter 1/...").
const _maxDescendDepth = 3;

/// Opens a folder or a zip/cbz file as a book.
///
/// A folder with no images but with sub-folders or archives opens its first
/// child book instead (decision Q12); the returned book's [BookSource.path]
/// is then that child.
Future<BookSource> openBook(String path) async {
  path = normalizeBookPath(path);
  final type = await FileSystemEntity.type(path);
  switch (type) {
    case FileSystemEntityType.directory:
      return _openFolder(path, 0);
    case FileSystemEntityType.file when isArchiveName(path):
      return ZipBookSource.open(path);
    case FileSystemEntityType.notFound:
      throw BookOpenException(path, 'not found');
    default:
      throw BookOpenException(path, 'not a folder or zip/cbz file');
  }
}

Future<BookSource> _openFolder(String folderPath, int depth) async {
  final scan = await Isolate.run(() => scanFolder(folderPath));
  if (scan.imageNames.isNotEmpty) {
    return FolderBookSource(folderPath, scan.imageNames);
  }
  if (depth < _maxDescendDepth) {
    for (final child in scan.childBooks) {
      try {
        return isArchiveName(child)
            ? await ZipBookSource.open(child)
            : await _openFolder(child, depth + 1);
      } on BookOpenException {
        continue; // empty or unreadable volume: try the next one
      }
    }
  }
  throw NoPagesException(folderPath);
}

/// The books (sub-folders and zip/cbz files) in the same folder as
/// [bookPath], in natural order, including [bookPath] itself.
/// Synchronous; call it from a background isolate.
List<String> listSiblingBooks(String bookPath) {
  bookPath = normalizeBookPath(bookPath);
  final books = scanFolder(p.dirname(bookPath)).childBooks
      .map(normalizeBookPath)
      .toList();
  // Make sure the book itself is in the list (e.g. a hidden folder that was
  // opened explicitly), at its sorted position.
  if (!books.contains(bookPath)) {
    final name = p.basename(bookPath);
    final at = books.indexWhere((b) => compareNatural(p.basename(b), name) > 0);
    books.insert(at < 0 ? books.length : at, bookPath);
  }
  return books;
}

/// Absolute, normalized, no trailing separator. Book paths are compared and
/// stored (reading progress) in this form.
String normalizeBookPath(String path) => p.normalize(p.absolute(path));

/// Opens the next ([direction] > 0) or previous book next to [bookPath]
/// ("same folder, natural order", spec §8.2). Books that turn out to be
/// empty or unreadable are skipped. Returns `null` when there is none.
Future<BookSource?> openAdjacentBook(String bookPath, int direction) async {
  assert(direction != 0);
  bookPath = normalizeBookPath(bookPath);
  final siblings = await Isolate.run(() => listSiblingBooks(bookPath));
  final step = direction > 0 ? 1 : -1;
  for (
    var i = siblings.indexOf(bookPath) + step;
    i >= 0 && i < siblings.length;
    i += step
  ) {
    try {
      return await openBook(siblings[i]);
    } on BookOpenException {
      continue;
    }
  }
  return null;
}
