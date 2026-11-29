import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komaflow/core/book/book_source.dart';
import 'package:komaflow/core/layout/view_mode.dart';
import 'package:komaflow/core/reader/reader_session.dart';
import 'package:komaflow/core/settings/app_settings.dart';
import 'package:komaflow/ui/reader_controller.dart';
import 'package:komaflow/ui/views/webtoon_view.dart';

class _FakeBook implements BookSource {
  _FakeBook(int count)
    : pages = List.generate(count, (i) => PageRef('${i + 1}.jpg'));
  @override
  String get path => '/webtoon';
  @override
  final List<PageRef> pages;
  @override
  BookKind get kind => BookKind.folder;
  @override
  Future<Uint8List> readPage(int index) async => Uint8List(0);
  @override
  String? filePathOf(int index) => null;
  @override
  Future<void> close() async {}
}

void main() {
  testWidgets('fill width widens the strip and keeps the line at the top '
      '(Q13)', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = ReaderSession()..isPageReady = (_) => true;
    final controller = ReaderController(
      session: session,
      settings: const AppSettings(),
      settingsFile: File(
        '${Directory.systemTemp.path}/iv_unused_settings.json',
      ),
    );
    await session.open(_FakeBook(10));
    session.setMode(ViewMode.webtoon);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WebtoonView(controller: controller, onCenterTap: () {}),
        ),
      ),
    );
    await tester.pump();

    double pageWidth() => tester
        .getSize(
          find
              .descendant(
                of: find.byKey(const ValueKey(0)),
                matching: find.byType(SizedBox),
              )
              .first,
        )
        .width;
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position;

    // Default: capped at webtoonMaxWidth in a 1600 wide window.
    expect(pageWidth(), webtoonMaxWidth);
    position().jumpTo(500);
    await tester.pump();

    controller.toggleWebtoonFillWidth();
    await tester.pump();
    expect(pageWidth(), 1600);
    // Every page is 1.6x taller now; the same line stays at the top.
    expect(position().pixels, closeTo(800, 0.01));

    controller.toggleWebtoonFillWidth();
    await tester.pump();
    expect(pageWidth(), webtoonMaxWidth);
    expect(position().pixels, closeTo(500, 0.01));

    await tester.pumpWidget(const SizedBox());
    controller.dispose(); // also cancels the pending settings save
    await tester.pump(const Duration(seconds: 2)); // scrollbar fade timers
  });
}
