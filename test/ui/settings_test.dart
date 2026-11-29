import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komaflow/core/reader/reader_session.dart';
import 'package:komaflow/core/settings/app_settings.dart';
import 'package:komaflow/ui/app.dart';
import 'package:komaflow/ui/reader_controller.dart';
import 'package:komaflow/ui/widgets/settings_sheet.dart';

void main() {
  test('appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });

  testWidgets('settings: the licenses entry opens the license page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ReaderController(
      session: ReaderSession(),
      settings: const AppSettings(),
      settingsFile: File(
        '${Directory.systemTemp.path}/iv_unused_settings.json',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSettingsSheet(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final entry = find.text('开源许可');
    await tester.scrollUntilVisible(
      entry,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text(appTitle), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
