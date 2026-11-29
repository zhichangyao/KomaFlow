import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../sort/natural_sort.dart';
import 'book_source.dart';
import 'image_formats.dart';

/// A folder whose images (directly inside it, not in sub-folders) are pages.
/// Sub-folders and archives inside it are separate books (spec §8.2).
class FolderBookSource implements BookSource {
  FolderBookSource(this.path, List<String> imageNames)
    : pages = List.unmodifiable(imageNames.map(PageRef.new)) {
    if (pages.isEmpty) throw NoPagesException(path);
  }

  @override
  final String path;

  @override
  BookKind get kind => BookKind.folder;

  @override
  final List<PageRef> pages;

  bool _closed = false;

  @override
  Future<Uint8List> readPage(int index) {
    if (_closed) return Future.error(StateError('book is closed'));
    // Async file I/O does not block the UI isolate.
    return File(p.join(path, pages[index].path)).readAsBytes();
  }

  @override
  String? filePathOf(int index) => p.join(path, pages[index].path);

  @override
  Future<void> close() async => _closed = true;
}

/// What a folder contains, from the reader's point of view.
class FolderScan {
  const FolderScan(this.imageNames, this.childBooks);

  /// Image file names directly inside the folder, naturally sorted.
  final List<String> imageNames;

  /// Absolute paths of sub-folders and zip/cbz files, naturally sorted.
  final List<String> childBooks;
}

/// Lists [folderPath]. Synchronous; call it from a background isolate.
FolderScan scanFolder(String folderPath) {
  final dir = Directory(folderPath);
  if (!dir.existsSync()) {
    throw BookOpenException(folderPath, 'folder not found');
  }
  final images = <String>[];
  final books = <String>[];
  for (final e in dir.listSync(followLinks: true)) {
    final name = p.basename(e.path);
    if (isIgnoredPath(name)) continue;
    if (e is Directory) {
      books.add(e.path);
    } else if (e is File) {
      if (isImageName(name)) {
        images.add(name);
      } else if (isArchiveName(name)) {
        books.add(e.path);
      }
    }
  }
  images.sort(compareNatural);
  books.sort((a, b) => compareNatural(p.basename(a), p.basename(b)));
  return FolderScan(images, books);
}
