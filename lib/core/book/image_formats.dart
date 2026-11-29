/// File types the app treats as pages / books.
library;

/// Image types Flutter's built-in decoder handles on every platform.
const flutterImageExtensions = {
  '.jpg',
  '.jpeg',
  '.jfif',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
};

/// Extra types decoded by the ImageIO plugin on macOS / iOS (phase 3).
/// Whether a given device can actually read them (AVIF needs macOS 13 /
/// iOS 16, JPEG XL macOS 14 / iOS 17) is decided when decoding; a page that
/// cannot be decoded shows an error placeholder.
const imageioOnlyExtensions = {
  '.heic',
  '.heif',
  '.avif',
  '.jxl',
  '.tif',
  '.tiff',
};

/// Every extension that is listed as a page.
const imageExtensions = {...flutterImageExtensions, ...imageioOnlyExtensions};

/// Archive types that open as a book.
const archiveExtensions = {'.zip', '.cbz'};

/// Lowercase extension including the dot (`.jpg`), or '' if none.
String imageExtensionOf(String name) => _extension(name);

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
