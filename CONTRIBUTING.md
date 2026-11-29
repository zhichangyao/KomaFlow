# Contributing to KomaFlow

Thanks for your interest! Bug reports, ideas and pull requests are all welcome. Issues and pull requests can be written in English or Chinese.

## Reporting a bug

Please include:

- your macOS (or iOS) version and Mac model,
- what you opened (folder or zip / cbz, image format, roughly how many pages),
- what you did, what you expected, and what happened instead.

Please don't attach copyrighted comics. A few test pages made with `tool/make_test_book.swift` (see below) are usually enough.

## Development setup

You need [Flutter](https://docs.flutter.dev/get-started/install/macos) 3.47.5 or later and Xcode.

```bash
git clone https://github.com/zhichangyao/KomaFlow.git
cd KomaFlow
flutter pub get
flutter run -d macos          # debug build
flutter test                  # unit and widget tests
flutter analyze               # must report no issues
dart format lib test tool     # format before committing
```

The iOS build must keep compiling (`flutter build ios --simulator`), even when a change is aimed at macOS.

### Release build

```bash
rm -rf build/macos
flutter build macos --release
codesign --verify --deep --strict build/macos/Build/Products/Release/KomaFlow.app
```

Start from a clean `build/macos`: incremental release builds can leave `App.framework` changed after the app was signed, which breaks the signature check.

### Installer

```bash
tool/make_dmg.sh
```

builds `dist/KomaFlow-<version>.dmg` (the app plus a shortcut to Applications) and its `.sha256` checksum; attach both to the GitHub release. It builds the committed code (`git archive HEAD`) in `/tmp/komaflow-release`, strips the executable's debug symbol map, and stops if any path from your home directory is left in the app, so commit before packaging. The version comes from `pubspec.yaml`. Without a certificate the app keeps its ad-hoc signature and users confirm the first launch (see the README). With an Apple Developer ID, set `DEVELOPER_ID` (and `NOTARY_PROFILE` for notarization); see the comments in the script.

The macOS App Sandbox is turned off because the app is not distributed through the App Store. Turning it on would need security-scoped bookmarks for the books the user opens; see the notes in `macos/Runner/*.entitlements`.

## Project layout

| Path | What it is |
|---|---|
| `lib/core/` | Pure Dart, no Flutter: folder and archive reading, natural sort, page layout, preloading, auto-play timing, reading progress, settings. `test/core_purity_test.dart` fails if Flutter is imported here. |
| `lib/ui/` | The Flutter app: reader screen, views, decoding, platform glue. `lib/ui/page_decoder.dart` picks Flutter's decoder or ImageIO per page, based on measurements. |
| `packages/imageio_decoder/` | Our own plugin: one Swift source for macOS and iOS (`sharedDarwinSource: true`) that decodes images with Apple's ImageIO at display size. |
| `test/` | Tests; `test/core/` mirrors `lib/core/`. |
| `tool/` | Development tools (below). |
| `docs/neeview-reference.md` | The behavior spec, including the confirmed design decisions (§8.4). |
| `docs/performance.md` | Performance measurements and how to reproduce them. |

## Guidelines

- Keep `lib/core/` free of Flutter so the reading logic stays testable without a UI.
- Add or update tests for behavior changes, especially in `lib/core/`.
- One topic per commit and per pull request; explain the "why" in the message.
- Changes to interaction (keys, buttons, defaults) should match or update the decisions in `docs/neeview-reference.md` §8.4.
- KomaFlow borrows behavior and ideas from [NeeView](https://github.com/neelabo/NeeView), never its code. Please don't copy code from NeeView or other projects into this repository.
- Add user-visible changes to the "Unreleased" section of [CHANGELOG.md](CHANGELOG.md).

## Development tools

- `tool/make_dmg.sh` builds the macOS installer (see [Installer](#installer)).
- `tool/make_test_book.swift` generates numbered test books (pages, wide spreads, webtoon strips):
  `swift tool/make_test_book.swift /tmp/books/Test 200 --wide-every 7`
- `tool/debug_client.dart` drives debug and profile builds through VM service hooks (`lib/ui/debug/debug_hooks.dart`): screenshots, reader commands, state, decoder benchmarks and frame-pacing statistics. The hooks are not compiled into release builds.
- `tool/make_icons.py` regenerates the macOS and iOS app icons from `assets/icon/komaflow_logo.jpg` (needs Pillow).

## License

KomaFlow is under the [PolyForm Noncommercial License 1.0.0](LICENSE). By contributing, you agree that your contributions are licensed under the same terms, and that the project's author may also license them under other terms, including commercial licenses. Contributions to `packages/imageio_decoder` are under that package's MIT License.
