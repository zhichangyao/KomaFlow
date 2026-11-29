import 'dart:io';

import 'package:komaflow/core/layout/page_frames.dart';
import 'package:komaflow/core/layout/view_mode.dart';
import 'package:komaflow/core/playback/playback_settings.dart';
import 'package:komaflow/core/settings/app_settings.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('defaults follow the confirmed decisions', () {
    const s = AppSettings();
    expect(s.endAction, EndAction.stop); // Q4
    expect(s.interval, const Duration(seconds: 5)); // Q2
    expect(s.scrollSpeed, 100); // Q3
    expect(s.direction, ReadingDirection.leftToRight); // Q6
    expect(s.fadeTransition, isFalse); // Q9
    expect(s.webtoonFillWidth, isFalse); // Q13
    expect((s.preloadAhead, s.preloadBehind), (4, 2));
  });

  test('save and load round-trip', () async {
    final dir = Directory.systemTemp.createTempSync('iv_settings_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'settings.json'));
    expect((await AppSettings.load(file)).endAction, EndAction.stop);

    await const AppSettings()
        .copyWith(
          endAction: EndAction.nextBook,
          interval: const Duration(milliseconds: 2500),
          scrollSpeed: 240,
          preloadAhead: 6,
          preloadBehind: 0,
          defaultMode: ViewMode.webtoon,
          direction: ReadingDirection.rightToLeft,
          fadeTransition: true,
          webtoonFillWidth: true,
        )
        .save(file);

    final s = await AppSettings.load(file);
    expect(s.endAction, EndAction.nextBook);
    expect(s.interval, const Duration(milliseconds: 2500));
    expect(s.scrollSpeed, 240);
    expect((s.preloadAhead, s.preloadBehind), (6, 0));
    expect(s.defaultMode, ViewMode.webtoon);
    expect(s.direction, ReadingDirection.rightToLeft);
    expect(s.fadeTransition, isTrue);
    expect(s.webtoonFillWidth, isTrue);
  });

  test('older files: the default for new books becomes the direction', () {
    final s = AppSettings.fromJson({'defaultDirection': 'rightToLeft'});
    expect(s.direction, ReadingDirection.rightToLeft);
    expect(s.toJson().containsKey('defaultDirection'), isFalse);
  });

  test('invalid values are clamped or ignored', () {
    final s = AppSettings.fromJson({
      'endAction': 'explode',
      'intervalMs': 10,
      'scrollSpeed': 99999,
      'preloadAhead': 0,
      'preloadBehind': 50,
      'fadeTransition': 'yes',
      'webtoonFillWidth': 1,
    });
    expect(s.endAction, EndAction.stop);
    expect(s.interval, PageInterval.min);
    expect(s.scrollSpeed, ScrollSpeed.max);
    expect(s.preloadAhead, 1);
    expect(s.preloadBehind, AppSettings.maxPreload);
    expect(s.fadeTransition, isFalse);
    expect(s.webtoonFillWidth, isFalse);
    expect(AppSettings.fromJson('garbage').endAction, EndAction.stop);
  });
}
