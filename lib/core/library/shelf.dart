import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../book/folder_book.dart';
import '../book/image_formats.dart';

/// The app's own book folder (iOS: Documents, visible in the Files app as
/// "On My iPhone › KomaFlow"), shown as a bookshelf.
enum ShelfKind {
  /// A zip / cbz file.
  archive,

  /// A folder with images directly inside: opens as a book.
  bookFolder,

  /// A folder without images but with books inside (e.g. a series):
  /// the shelf browses into it.
  seriesFolder,
}

class ShelfEntry {
  const ShelfEntry(this.name, this.path, this.kind);

  final String name;
  final String path;
  final ShelfKind kind;

  bool get isBook => kind != ShelfKind.seriesFolder;

  @override
  String toString() => 'ShelfEntry($name, $kind)';
}

/// Lists [folder] as a shelf, in natural order. Empty folders and files that
/// are not books are left out. Synchronous; see [loadShelf].
List<ShelfEntry> listShelf(String folder) {
  final scan = scanFolder(folder);
  final entries = <ShelfEntry>[];
  for (final path in scan.childBooks) {
    final name = p.basename(path);
    if (isArchiveName(name)) {
      entries.add(ShelfEntry(name, path, ShelfKind.archive));
      continue;
    }
    final FolderScan inner;
    try {
      inner = scanFolder(path);
    } on Exception {
      continue; // unreadable folder
    }
    if (inner.imageNames.isNotEmpty) {
      entries.add(ShelfEntry(name, path, ShelfKind.bookFolder));
    } else if (inner.childBooks.isNotEmpty) {
      entries.add(ShelfEntry(name, path, ShelfKind.seriesFolder));
    }
  }
  return entries;
}

/// [listShelf] on a background isolate.
Future<List<ShelfEntry>> loadShelf(String folder) =>
    Isolate.run(() => listShelf(folder));

/// Copies [source] into [libraryDir] and returns the new path. If the name is
/// taken, " (2)", " (3)", ... is added before the extension.
Future<String> importIntoLibrary(String source, String libraryDir) async {
  await Directory(libraryDir).create(recursive: true);
  final ext = p.extension(source);
  final base = p.basenameWithoutExtension(source);
  var target = p.join(libraryDir, '$base$ext');
  for (
    var n = 2;
    await File(target).exists() || await Directory(target).exists();
    n++
  ) {
    target = p.join(libraryDir, '$base ($n)$ext');
  }
  await File(source).copy(target);
  return target;
}

/// Reading-progress key for a book: books inside [libraryDir] are keyed by
/// their path relative to it, because iOS can move the app's data folder
/// between launches (absolute paths would lose all progress). Other books
/// keep their absolute path.
String Function(String bookPath) libraryProgressKey(String libraryDir) {
  final root = p.normalize(libraryDir);
  return (bookPath) {
    final path = p.normalize(bookPath);
    return p.isWithin(root, path)
        ? 'library:${p.relative(path, from: root)}'
        : path;
  };
}
