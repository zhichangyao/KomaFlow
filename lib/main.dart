import 'dart:io';

import 'package:flutter/widgets.dart';

import 'ui/app.dart';

/// Opens a book passed on the command line, e.g.
/// `image_viewer.app/Contents/MacOS/image_viewer ~/Comics/Vol1`.
/// Only an existing path counts: macOS and Xcode add flags of their own.
void main(List<String> args) {
  final path = args
      .where(
        (a) =>
            !a.startsWith('-') &&
            FileSystemEntity.typeSync(a) != FileSystemEntityType.notFound,
      )
      .firstOrNull;
  runApp(ImageViewerApp(initialPath: path));
}
