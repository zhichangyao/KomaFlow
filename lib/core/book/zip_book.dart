import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import '../sort/natural_sort.dart';
import 'book_source.dart';
import 'filename_encoding.dart';
import 'image_formats.dart';

/// A zip / cbz archive. All archive work runs on one long-lived worker
/// isolate that keeps the zip's central directory in memory and inflates a
/// single entry per request (like NeeView's on-demand zip reading, spec §5.6).
/// Entries are never cached in the worker; caching is the preloader's job.
class ZipBookSource implements BookSource {
  ZipBookSource._(
    this.path,
    this.pages,
    this._isolate,
    this._toWorker,
    this._fromWorker,
    this._exitPort,
    this._exited,
  );

  /// Opens [zipPath] on a new worker isolate and lists its image entries.
  /// Throws [NoPagesException] if it has no images, [BookOpenException] if
  /// it cannot be read.
  static Future<ZipBookSource> open(String zipPath) async {
    final fromWorker = ReceivePort();
    final exitPort = ReceivePort();
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(
        _workerMain,
        (fromWorker.sendPort, zipPath),
        onExit: exitPort.sendPort,
        debugName: 'zip:$zipPath',
      );
    } catch (e) {
      fromWorker.close();
      exitPort.close();
      throw BookOpenException(zipPath, 'cannot start worker: $e');
    }

    final exited = Completer<void>();
    exitPort.listen((_) {
      if (!exited.isCompleted) exited.complete();
    });

    final messages = StreamIterator<Object?>(fromWorker);
    final first = await Future.any([
      messages.moveNext().then((_) => messages.current),
      // If the worker dies, give an error it sent just before a moment to
      // arrive (ports are not ordered relative to each other).
      exited.future
          .then((_) => Future<void>.delayed(const Duration(milliseconds: 200)))
          .then((_) => null),
    ]);

    switch (first) {
      case ['ready', final SendPort toWorker, final List<Object?> names]:
        final source = ZipBookSource._(
          zipPath,
          List.unmodifiable(names.cast<String>().map(PageRef.new)),
          isolate,
          toWorker,
          messages,
          exitPort,
          exited.future,
        );
        unawaited(source._listen());
        return source;
      case ['nopages']:
        fromWorker.close();
        exitPort.close();
        throw NoPagesException(zipPath);
      case ['error', final String message]:
        fromWorker.close();
        exitPort.close();
        throw BookOpenException(zipPath, message);
      default:
        fromWorker.close();
        exitPort.close();
        isolate.kill(priority: Isolate.immediate);
        throw BookOpenException(zipPath, 'worker exited unexpectedly');
    }
  }

  @override
  final String path;

  @override
  BookKind get kind => BookKind.archive;

  @override
  final List<PageRef> pages;

  final Isolate _isolate;
  final SendPort _toWorker;
  final StreamIterator<Object?> _fromWorker;
  final ReceivePort _exitPort;
  final Future<void> _exited;

  final _pending = <int, Completer<Uint8List>>{};
  var _nextId = 0;
  var _closed = false;

  Future<void> _listen() async {
    unawaited(_exited.then((_) => _failAll('zip worker exited')));
    while (await _fromWorker.moveNext()) {
      switch (_fromWorker.current) {
        case ['page', final int id, final TransferableTypedData data]:
          _pending.remove(id)?.complete(data.materialize().asUint8List());
        case ['fail', final int id, final String message]:
          _pending.remove(id)?.completeError(BookOpenException(path, message));
      }
    }
  }

  void _failAll(String message) {
    _closed = true;
    for (final c in _pending.values) {
      c.completeError(StateError(message));
    }
    _pending.clear();
  }

  @override
  Future<Uint8List> readPage(int index) {
    if (_closed) return Future.error(StateError('book is closed'));
    RangeError.checkValidIndex(index, pages);
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    _toWorker.send(['read', id, index]);
    return completer.future;
  }

  /// Entries live inside the archive; there is no file to hand out.
  @override
  String? filePathOf(int index) => null;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _toWorker.send(const ['close']);
    for (final c in _pending.values) {
      c.completeError(StateError('book is closed'));
    }
    _pending.clear();
    // Give the worker a moment to close its file handle, then make sure.
    await _exited.timeout(
      const Duration(seconds: 2),
      onTimeout: () => _isolate.kill(priority: Isolate.immediate),
    );
    await _fromWorker.cancel();
    _exitPort.close();
  }
}

/// Image entry names of the zip at [zipPath] in reading order.
/// Synchronous; used by the worker and by tests.
({InputFileStream input, List<(String, ArchiveFile)> pages}) _openZip(
  String zipPath,
) {
  final input = InputFileStream(zipPath);
  try {
    // throwOnError: a file that is not a zip must fail loudly instead of
    // decoding as an empty archive (which would look like "no images").
    final archive = ZipDecoder(filenameEncoding: const Utf8ThenGbkEncoding())
        .decodeStream(input, throwOnError: true);
    final pages = <(String, ArchiveFile)>[
      for (final f in archive.files)
        if (f.isFile)
          if (f.name.replaceAll(r'\', '/') case final name
              when isImageName(name) && !isIgnoredPath(name))
            (name, f),
    ]..sort((a, b) => comparePaths(a.$1, b.$1));
    return (input: input, pages: pages);
  } catch (_) {
    input.closeSync();
    rethrow;
  }
}

void _workerMain((SendPort, String) args) {
  final (toMain, zipPath) = args;

  final InputFileStream input;
  final List<ArchiveFile> files;
  try {
    final opened = _openZip(zipPath);
    input = opened.input;
    files = [for (final e in opened.pages) e.$2];
    if (files.isEmpty) {
      input.closeSync();
      toMain.send(const ['nopages']);
      return;
    }
    final inbox = ReceivePort();
    toMain.send([
      'ready',
      inbox.sendPort,
      [for (final e in opened.pages) e.$1],
    ]);

    inbox.listen((message) {
      switch (message) {
        case ['read', final int id, final int index]:
          try {
            final file = files[index];
            final out = OutputMemoryStream(
              size: file.size > 0 ? file.size : null,
            );
            // decompress(out) streams the entry into [out] without keeping a
            // copy inside the ArchiveFile (readBytes() would cache it).
            file.decompress(out);
            toMain.send([
              'page',
              id,
              TransferableTypedData.fromList([out.getBytes()]),
            ]);
          } catch (e) {
            toMain.send(['fail', id, 'cannot read page $index: $e']);
          }
        case ['close']:
          inbox.close();
          input.closeSync();
          Isolate.exit();
      }
    });
  } catch (e) {
    toMain.send(['error', 'cannot read archive: $e']);
  }
}
