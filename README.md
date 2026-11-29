<p align="center">
  <img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="128" alt="KomaFlow icon">
</p>

<h1 align="center">KomaFlow</h1>

<p align="center">
  A manga and image reader for macOS that turns the pages for you.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-orange.svg" alt="License: PolyForm Noncommercial 1.0.0"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2012%2B%20%7C%20iOS%2015%2B-lightgrey.svg" alt="Platform: macOS 12+ | iOS 15+">
  <img src="https://img.shields.io/badge/Flutter-3.47%2B-02569B.svg?logo=flutter" alt="Flutter 3.47+">
</p>

<p align="center"><b>English</b> | <a href="README.zh-CN.md">简体中文</a></p>

KomaFlow plays a comic like a slideshow: it turns the pages in order, or scrolls a webtoon down, at a speed you can change while it plays. It opens folders and zip / cbz files, remembers where you stopped, and stays smooth on books with hundreds of pages.

![Two-page view with the control bar](docs/images/two-page.png)

![Webtoon mode](docs/images/webtoon.png)

> The interface is in Simplified Chinese for now.

## Features

- **Auto-play**: turns pages every 0.5–30 seconds. Change the speed with `+` / `-` or the slider and it applies to the current page right away. At the last page it stops, starts over, or opens the next book.
- **Webtoon mode**: one long vertical strip that scrolls by itself (10–1000 px/s). Scroll by hand at any time; auto-scroll carries on when you let go. `W` makes the strip fill the screen.
- **Single and two-page view**, left-to-right or right-to-left. In two-page view, wide pages are shown alone and the cover can be shown on its own.
- **Opens** folders and zip / cbz files by drag and drop, the open button or the command line. Zip files with GBK file names work. A folder of volumes opens its first volume, and "next book" moves through them.
- **Formats**: JPEG, PNG, GIF, WebP, BMP, and through Apple's ImageIO also HEIC / HEIF, AVIF (macOS 13+), JPEG XL (macOS 14+) and TIFF.
- **Natural sort**: `2.jpg` comes before `10.jpg`.
- **Remembers** the page and the display mode of every book. A finished book opens at the first page again.
- **Fast**: only the pages around the current one are decoded, at screen size, so 500+ page books stay smooth and memory stays flat.
- **Stays out of the way**: the screen does not sleep while playing, and playback pauses when the window is minimized or hidden.
- **iOS** (secondary): a bookshelf of the books in the app's folder, tap zones and swipes.

## Requirements

macOS 12 or later, on Apple silicon or Intel.

## Installation

1. Download `KomaFlow-<version>.dmg` from [Releases](https://github.com/zhichangyao/KomaFlow/releases/latest).
2. Open it and drag **KomaFlow** onto **Applications**.
3. Open KomaFlow. The first time, macOS says it cannot verify the app, because KomaFlow is not signed with an Apple Developer ID yet. Click **Done**, open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the message about KomaFlow, then confirm. This is needed only once. (On macOS 12: **System Preferences › Security & Privacy › General**.)

To build KomaFlow yourself, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Usage

1. Drag a folder or a zip / cbz file onto the window, or click the folder button (`⌘O`).
2. Press `Space` to start auto-play; `+` / `-` change the speed while it plays.
3. Switch between single page, two pages and webtoon in the bar at the bottom (move the mouse to show it). Settings (end of book, fade, preloading, reading direction) are behind the sliders icon.

You can also open a book from the terminal:

```bash
/Applications/KomaFlow.app/Contents/MacOS/KomaFlow ~/Comics/SomeBook.cbz
```

### Keyboard shortcuts

| Key | Action |
|---|---|
| `←` / `→` | Turn the page left / right (follows the reading direction) |
| `Shift` + `←` / `→` | Move by one page (fixes two-page pairing) |
| `Space` | Start / pause auto-play |
| `+` / `-` | Raise / lower the speed value shown: seconds per page, or px/s in webtoon mode |
| `W` | Webtoon: fill the width and go full screen / back |
| `F` / `Esc` | Full screen / leave full screen |
| `Home` / `End` | First / last page |
| `⌘O` | Open |

### iOS

There is no App Store version; to run KomaFlow on an iPhone or iPad (iOS 15 or later), build it with Xcode (see [CONTRIBUTING.md](CONTRIBUTING.md)). The app has its own folder, shown in the Files app as **On My iPhone › KomaFlow**. Put zip / cbz files or comic folders there (Files, AirDrop, or Finder on a Mac) and they appear on the bookshelf, or use the import button (导入 zip / cbz) on the shelf. Tap the left / middle / right of the screen or swipe to turn pages.

## Known limitations

- Animated GIF / WebP / APNG show only their first frame.
- No rar / 7z, and no archives inside archives.
- On iOS, books are copied into the app's folder; files in iCloud Drive or other locations cannot be opened in place.
- Zip file names that are not UTF-8 are read as GBK; other encodings such as Shift-JIS cannot be chosen yet.
- "At the end: stop / loop / next book" applies to auto-play only.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test and find your way around the code, and [CHANGELOG.md](CHANGELOG.md) for what changed in each version.

## Acknowledgements

KomaFlow's behavior is modeled on [NeeView](https://github.com/neelabo/NeeView), the open-source image viewer for Windows by neelabo (MIT License), especially its slideshow, two-page view, natural sorting and preloading. Only ideas and behavior were borrowed; no NeeView code is used. Many thanks to NeeView's author and contributors.

## License

KomaFlow is source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE). You may use, change and share it for any noncommercial purpose: personal use, study, hobby projects, and use by schools, charities and public institutions. **Commercial use is not permitted.** For a commercial license, contact the author on [GitHub](https://github.com/zhichangyao).

The ImageIO plugin in [`packages/imageio_decoder`](packages/imageio_decoder) is under the MIT License.

© 2026 zhichangyao
