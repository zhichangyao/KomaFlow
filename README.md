<p align="center"><img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="128" alt="KomaFlow"></p>

# KomaFlow

[中文](#中文) | [English](#english)

---

## 中文

**KomaFlow**（漫流）是一个开源的 Mac 漫画 / 图片阅读器，核心是**自动播放**：按顺序自动翻页，播放中可以随时调整速度，并且立即生效。用 Flutter 编写，第一版发布 macOS，同时保证 iOS 可以编译运行。

名字的由来：コマ（koma）是日语里漫画的「分格」，flow 是「流动」：漫画一格格自己往下走。

> 状态：第 3 阶段已完成：MVP 功能加上 ImageIO 原生解码（HEIC / AVIF / JPEG XL）。可以在 macOS 上使用，iOS 可以编译运行。

### 功能（MVP 目标）

- 打开文件夹或 zip / cbz（支持拖进窗口）
- 图片格式：JPEG、PNG、GIF、WebP、BMP，以及通过系统 ImageIO 支持的 HEIC / HEIF、AVIF、JPEG XL、TIFF（AVIF 需要 macOS 13 / iOS 16，JPEG XL 需要 macOS 14 / iOS 17）
- 文件名自然排序（`1, 2, 10`）
- 单页 / 双页显示，支持左→右和右→左两种阅读方向
- 自动播放：空格开始/暂停；滑块或 `+` / `-` 实时调速；读到最后可以选择停止、循环或打开下一本；播放期间屏幕不休眠；窗口最小化时自动暂停
- 条漫模式：按设定速度连续向下滚动，速度同样可以实时调
- 记住每本书读到第几页
- 只按显示尺寸解码当前页附近的几页，打开 500 页以上的漫画也不卡

### 快捷键

| 按键 | 作用 |
|---|---|
| ← / → | 往左 / 往右翻页（跟随阅读方向） |
| Shift + ← / → | 只移动一页（修正双页配对） |
| 空格 | 开始 / 暂停自动播放 |
| `+` / `-` | 调大 / 调小速度数值：翻页时是每页停留的秒数，条漫时是滚动速度 |
| W | 条漫：铺满宽度并进入全屏 / 恢复默认宽度（最宽 1000；全屏如果是 W 打开的就一起退出） |
| F | 切换全屏 |
| Esc | 退出全屏 |

iOS：点屏幕左 / 中 / 右三个区域，或左右滑动。

### iOS 上怎么放书

App 有自己的文件夹，在“文件”App 里显示为 **我的 iPhone › KomaFlow**。把 zip / cbz 或整个漫画文件夹放进去（用“文件”App、AirDrop 或 Mac 上的 Finder 同步都可以），启动页的“我的书架”就会列出来；也可以在书架上点“导入 zip / cbz”，从别处选文件复制进来。阅读进度、“下一本”在书架里的书之间都能用。

### 构建

需要 Flutter 3.47.5 或更高版本，以及 Xcode。

```bash
flutter pub get
flutter run -d macos
```

```bash
flutter test
```

也可以在命令行里直接打开一本书：

```bash
build/macos/Build/Products/Debug/KomaFlow.app/Contents/MacOS/KomaFlow ~/Comics/某本漫画.cbz
```

macOS 版目前关闭了 App 沙盒（不上架 App Store）。以后上架需要改用 security-scoped bookmark，说明写在 `macos/Runner/*.entitlements` 的注释里。

### 已知限制

- 动图（GIF / WebP / APNG）只显示第一帧。
- 还不支持 rar / 7z，也不支持压缩包里再套压缩包。
- iOS 上的书要先放进 App 自己的文件夹（会占用一份存储空间），还不能直接打开 iCloud 云盘等其他位置的文件。
- zip 里的文件名不是 UTF-8 时，按 GBK 解码；还不能手动切换成 Shift-JIS 等其他编码。
- 手动翻到最后一页时只会提示“已经是最后一页”。“读到最后：停止 / 循环 / 下一本”这个设置只在自动播放时生效。

### 开发工具

- `tool/make_test_book.swift`：生成带页码的测试书（普通页、横图对页、条漫长图）。
- `tool/debug_client.dart`：debug 和 profile 构建会注册 VM service 钩子，可以用它截图、翻页、读取状态和帧时间统计（release 构建里没有这些钩子）。
- `tool/make_icons.py`：从 `assets/icon/komaflow_logo.jpg` 生成 macOS 和 iOS 的 App 图标（需要 Pillow）。
- 性能验证结果见 `docs/performance.md`：600 页的书以每秒 20 页的速度连续翻页，没有一帧超过 16 ms，内存保持不变；里面还有 ImageIO 和 Flutter 解码速度的逐格式对比。

### 代码结构

- `lib/core/`：纯 Dart，不依赖 Flutter。负责文件扫描、自然排序、解压、页面列表、预加载、自动播放调度、阅读进度。`test/core_purity_test.dart` 会检查这一层有没有引用 Flutter。
- `lib/ui/`：Flutter 界面层。每一页用哪个解码器，由测量结果决定（`lib/ui/page_decoder.dart`）。
- `packages/imageio_decoder/`：本项目自己的插件，用一份 Swift 代码同时支持 macOS 和 iOS（`sharedDarwinSource: true`），通过 ImageIO 按显示尺寸解码。
- `docs/neeview-reference.md`：参考 NeeView 整理的功能规格。

### 致谢

本项目的功能设计参考了 Windows 上的开源图片阅读器 [NeeView](https://github.com/neelabo/NeeView)（作者 neelabo，MIT 许可），尤其是幻灯片、双页显示、自然排序和预加载这几部分的行为。本项目只借鉴了它的设计思路和行为，没有使用它的代码。感谢 NeeView 的作者和贡献者。

### 许可

[MIT](LICENSE) © 2026 zhichangyao

---

## English

**KomaFlow** is an open-source manga / image reader for macOS built around **auto-play**: pages turn by themselves, and you can change the speed while it plays, with the change taking effect right away. Written in Flutter; the first release targets macOS, and iOS is kept building and running from day one.

The name: *koma* (コマ) is Japanese for a manga panel, and the panels *flow* on by themselves.

> Status: phase 3 done: the MVP plus native ImageIO decoding (HEIC / AVIF / JPEG XL). Usable on macOS, builds and runs on iOS.

### Features (MVP goals)

- Open a folder or a zip / cbz file (drag and drop onto the window works too)
- Formats: JPEG, PNG, GIF, WebP, BMP, plus HEIC / HEIF, AVIF, JPEG XL and TIFF through the system's ImageIO (AVIF needs macOS 13 / iOS 16, JPEG XL macOS 14 / iOS 17)
- Natural file-name sorting (`1, 2, 10`)
- Single-page and two-page (spread) view, left-to-right or right-to-left
- Auto-play: Space to start/pause; slider or `+` / `-` to change speed live; at the last page stop, loop, or open the next book; the screen stays awake while playing; pauses when the window is minimized
- Webtoon mode: continuous scrolling at a set speed, also adjustable live
- Remembers the page you were on in every book
- Decodes only the pages near the current one, at display size, so 500+ page books stay smooth

### Keys

| Key | Action |
|---|---|
| ← / → | Turn the page left / right (follows reading direction) |
| Shift + ← / → | Move by a single page (fix spread pairing) |
| Space | Start / pause auto-play |
| `+` / `-` | Raise / lower the speed value shown: seconds per page when paging, scroll speed in webtoon mode |
| W | Webtoon: fill the width and go full screen / back to the default width (at most 1000; leaves full screen if W entered it) |
| F | Toggle full screen |
| Esc | Leave full screen |

iOS: tap the left / center / right third of the screen, or swipe left / right.

### Books on iOS

The app has its own folder, shown in the Files app as **On My iPhone › KomaFlow**. Put zip / cbz files or whole comic folders there (Files, AirDrop or Finder sync from a Mac) and they appear on the start screen's bookshelf; "Import zip / cbz" on the shelf copies a file in from elsewhere. Reading progress and "next book" work across the shelf.

### Build

Requires Flutter 3.47.5 or later and Xcode.

```bash
flutter pub get
flutter run -d macos
```

```bash
flutter test
```

A book can also be opened from the command line:

```bash
build/macos/Build/Products/Debug/KomaFlow.app/Contents/MacOS/KomaFlow ~/Comics/SomeBook.cbz
```

The macOS App Sandbox is off for now (no App Store release). Shipping on the App Store will need security-scoped bookmarks; see the notes in `macos/Runner/*.entitlements`.

### Known limitations

- Animated GIF / WebP / APNG show their first frame only.
- No rar / 7z yet, no archives inside archives.
- On iOS, books must be copied into the app's own folder (uses storage); opening files in place from iCloud Drive and other providers is not supported yet.
- Zip entry names that are not UTF-8 are decoded as GBK; no manual switch to Shift-JIS etc. yet.
- Turning past the last page by hand only shows a notice; "at the end: stop / loop / next book" applies to auto-play.

### Development tools

- `tool/make_test_book.swift` generates numbered test books (pages, spreads, webtoon strips).
- `tool/debug_client.dart` drives debug / profile builds through VM service hooks: screenshots, commands, state and frame timings (absent from release builds).
- `tool/make_icons.py` generates the macOS and iOS app icons from `assets/icon/komaflow_logo.jpg` (needs Pillow).
- Performance results are in `docs/performance.md`: a 600-page book paged at 20 pages/s with no frame over 16 ms and flat memory, plus a per-format ImageIO vs Flutter decoding comparison.

### Layout

- `lib/core/`: pure Dart, no Flutter imports. File scanning, natural sort, archive reading, page list, preloading, auto-play scheduling, reading progress. `test/core_purity_test.dart` enforces this.
- `lib/ui/`: the Flutter UI. The decoder for each page is chosen from measurements (`lib/ui/page_decoder.dart`).
- `packages/imageio_decoder/`: our own plugin, one Swift source for macOS and iOS (`sharedDarwinSource: true`), decoding through ImageIO at display size.
- `docs/neeview-reference.md`: the behavior spec written from studying NeeView.

### Acknowledgements

The feature design of this project is based on [NeeView](https://github.com/neelabo/NeeView), an open-source image viewer for Windows by neelabo (MIT License), especially its slideshow, two-page view, natural sorting and preloading behavior. Only ideas and behavior were borrowed; no NeeView code is used. Many thanks to NeeView's author and contributors.

### License

[MIT](LICENSE) © 2026 zhichangyao
