/// File types the app treats as pages / books.
library;

/// Image types Flutter's built-in decoder handles on macOS and iOS.
/// (HEIC / AVIF / JXL come with the ImageIO plugin in phase 3.)
const imageExtensions = {
  '.jpg',
  '.jpeg',
  '.jfif',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
};

/// Archive types that open as a book.
const archiveExtensions = {'.zip', '.cbz'};

String _extension(String name) {
  final slash = name.lastIndexOf('/');
  final dot = name.lastIndexOf('.');
  if (dot <= slash + 1) return ''; // no dot, or a dot file like ".jpg"
  return name.substring(dot).toLowerCase();
}

bool isImageName(String name) => imageExtensions.contains(_extension(name));

bool isArchiveName(String name) => archiveExtensions.contains(_extension(name));

/// Hidden files, macOS resource forks and metadata folders are never pages.
bool isIgnoredPath(String relativePath) {
  for (final segment in relativePath.split('/')) {
    if (segment.startsWith('.') || segment == '__MACOSX') return true;
  }
  return false;
}
