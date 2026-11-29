import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/library/shelf.dart';
import '../app.dart' show appTitle;
import '../reader_controller.dart';

/// iOS start screen: the books in the app's own folder (Documents, shown in
/// the Files app as "On My iPhone › KomaFlow"). Folders of volumes are
/// browsed into; books open on tap. Shows how far each book was read.
class ShelfView extends StatefulWidget {
  const ShelfView({
    super.key,
    required this.controller,
    required this.onImport,
  });

  final ReaderController controller;
  final VoidCallback onImport;

  @override
  State<ShelfView> createState() => _ShelfViewState();
}

class _ShelfViewState extends State<ShelfView> {
  List<ShelfEntry>? _entries;
  int _loadedVersion = -1;
  String? _loadedFolder;
  late final AppLifecycleListener _lifecycle;

  ReaderController get _c => widget.controller;
  String get _root => _c.libraryDir!;
  String get _folder => _c.shelfFolder ?? _root;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onControllerChanged);
    // Books may have been added in the Files app meanwhile.
    _lifecycle = AppLifecycleListener(onResume: _reload);
    _reload();
  }

  @override
  void dispose() {
    _c.removeListener(_onControllerChanged);
    _lifecycle.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_c.shelfVersion != _loadedVersion || _folder != _loadedFolder) {
      unawaited(_reload());
    }
  }

  Future<void> _reload() async {
    final folder = _folder;
    _loadedVersion = _c.shelfVersion;
    _loadedFolder = folder;
    List<ShelfEntry> entries;
    try {
      entries = await loadShelf(folder);
    } catch (_) {
      entries = const [];
    }
    if (mounted && folder == _folder) setState(() => _entries = entries);
  }

  void _open(ShelfEntry e) {
    if (e.isBook) {
      unawaited(_c.openPath(e.path));
    } else {
      _c.shelfFolder = e.path;
      unawaited(_reload());
    }
  }

  void _up() {
    _c.shelfFolder = p.dirname(_folder);
    unawaited(_reload());
  }

  String? _progressText(ShelfEntry e) {
    if (!e.isBook) return null;
    final saved = _c.session.progress?[_c.session.progressKey(e.path)];
    if (saved == null) return null;
    if (saved.finished) return '已读完';
    final i = saved.pageIndex, n = saved.pageCount;
    return i != null && n != null ? '读到 ${i + 1} / $n' : '读过';
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = p.equals(_folder, _root);
    final entries = _entries;
    final theme = Theme.of(context);

    return SafeArea(
      child: Column(
        children: [
          ListTile(
            leading: atRoot
                ? const Icon(Icons.auto_stories_outlined)
                : IconButton(
                    tooltip: '返回上一层',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: _up,
                  ),
            title: Text(
              atRoot ? '我的书架' : p.basename(_folder),
              style: theme.textTheme.titleLarge,
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: entries == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: entries.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 120),
                              Center(
                                child: Text(
                                  '书架还是空的',
                                  style: TextStyle(color: Colors.white54),
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            itemCount: entries.length,
                            itemBuilder: (context, i) {
                              final e = entries[i];
                              final progress = _progressText(e);
                              return ListTile(
                                leading: Icon(switch (e.kind) {
                                  ShelfKind.archive => Icons.menu_book,
                                  ShelfKind.bookFolder =>
                                    Icons.photo_library_outlined,
                                  ShelfKind.seriesFolder =>
                                    Icons.folder_outlined,
                                }),
                                title: Text(
                                  e.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: progress == null
                                    ? null
                                    : Text(progress),
                                trailing: e.isBook
                                    ? null
                                    : const Icon(Icons.chevron_right),
                                onTap: () => _open(e),
                              );
                            },
                          ),
                  ),
          ),
          if (_c.error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                _c.error!,
                style: const TextStyle(color: Colors.orangeAccent),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _c.isOpening ? null : widget.onImport,
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('导入 zip / cbz'),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              '也可以在“文件”App 里把漫画（zip / cbz 或整个文件夹）放到\n我的 iPhone › $appTitle',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ),
        ],
      ),
    );
  }
}
