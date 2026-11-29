# Changelog

All notable changes to KomaFlow are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-11-29

First version, under the PolyForm Noncommercial License 1.0.0.

### Added

- Open folders and zip / cbz files (drag and drop, open button, command line); zip file names in GBK; folders of volumes open their first volume.
- JPEG, PNG, GIF, WebP and BMP, plus HEIC / HEIF, AVIF, JPEG XL and TIFF through Apple's ImageIO.
- Natural sorting of file names.
- Single-page, two-page and webtoon view; left-to-right or right-to-left reading (one app-wide setting).
- Auto-play: 0.5–30 seconds per page, live speed changes with `+` / `-` or the slider; at the end of a book stop, loop or open the next book; optional fade between pages.
- Webtoon auto-scroll at 10–1000 px/s; manual scrolling takes over and auto-scroll resumes; `W` fills the width and goes full screen.
- Reading progress and display mode remembered per book; finished books start over.
- Screen stays awake during playback; playback pauses when the window is minimized or hidden.
- Display-size decoding of only the pages near the current one, for smooth reading of large books.
- iOS: bookshelf of the app's folder (visible in the Files app), import, tap zones and swipes.
- macOS installer (`KomaFlow-0.1.0.dmg`) for Apple silicon and Intel Macs, built by `tool/make_dmg.sh`.
- Settings › 关于 › 开源许可: the app's version and license, and the licenses of all libraries it is built from.

[Unreleased]: https://github.com/zhichangyao/KomaFlow/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/zhichangyao/KomaFlow/releases/tag/v0.1.0
