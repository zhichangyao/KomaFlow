# 性能验证记录

日期：2026-11-29。环境：Apple Silicon Mac，macOS 27，Flutter 3.47.5（Impeller / Metal），**profile 构建**。窗口 800×600 逻辑像素，devicePixelRatio 2。

## 测试数据

用 `tool/make_test_book.swift` 生成 600 页、每页 1400×2000 的 JPEG（共 44 MB），分别打包成：

- 文件夹（`Big600/`）
- 不压缩的 cbz（`zip -0`，42 MB）
- deflate 压缩的 cbz（`zip -9`）

```bash
swift tool/make_test_book.swift /tmp/books/Big600 600
(cd /tmp/books/Big600 && zip -q -0 -r ../Big600.cbz .)
```

## 方法

profile 构建会注册调试钩子（`lib/ui/debug/debug_hooks.dart`，release 构建里没有），用 `tool/debug_client.dart` 通过 VM service 驱动：

- `burst:100:150`：在 App 内部每 150 ms 翻一页，连翻 100 页（6.7 页/秒）；
- `burst:100:50`：每 50 ms 翻一页（20 页/秒，比按住方向键的自动重复还快）；
- `page:550`、`page:5`：跨大半本书跳页；
- 用 `SchedulerBinding.addTimingsCallback` 统计每一帧的 build / raster 时间；用 `ps` 读进程内存（RSS）。

## 结果

| 书 | 场景 | 超过 16 ms 的帧 | build p99 | raster p99 | 解码后保留的页数 | 解码占用 | 进程内存 |
|---|---|---|---|---|---|---|---|
| 不压缩 cbz | 6.7 页/秒 × 100 | **0** / 1098 | 2.6 ms | 1.8 ms | 7 | 26.9 MB | 160 MB |
| 不压缩 cbz | 20 页/秒 × 100 | **0** / 605 | 1.1 ms | 1.6 ms | 7 | 26.9 MB | 159 MB |
| deflate cbz | 6.7 页/秒 × 100 | **0** / 1080 | 5.4 ms | 1.8 ms | 7 | 26.9 MB | 153 MB |
| deflate cbz | 20 页/秒 × 100 | **0** / 605 | 1.2 ms | 0.7 ms | 7 | 26.9 MB | 154 MB |
| 文件夹 | 6.7 页/秒 × 100 | **0** / 1073 | 5.0 ms | 1.7 ms | 7 | 26.9 MB | 151 MB |
| 文件夹 | 20 页/秒 × 100 | **0** / 605 | 2.5 ms | 1.5 ms | 7 | 26.9 MB | 152 MB |

- **保留的页数一直是 7**（当前 1 页 + 往后 4 页 + 往前 2 页）：离开窗口的页会立即释放，翻多少页内存都不涨。
- **按显示尺寸解码**：1400×2000 的页在 1600×1200 物理像素的窗口里解码成 840×1200，每页约 4 MB，而不是原图的 11.2 MB。
- **打开书**（App 已经在运行）：文件夹和不压缩 cbz 几乎立即就能打开；deflate cbz 大约 0.6 秒（worker isolate 要读取文件目录并解压第一页）。在每种情况下，书打开后约 0.5 秒内第一页就显示出来了。
- **跳页**：跨大半本书跳页时，会有 1–2 帧略超 16 ms（新页的纹理上传，deflate cbz 上有一帧 build 用了 23.6 ms），连续翻页时没有这种情况。

## 自己复现

```bash
flutter build macos --profile
build/macos/Build/Products/Profile/KomaFlow.app/Contents/MacOS/KomaFlow /tmp/books/Big600.cbz
# 日志里会打印 "The Dart VM service is listening on http://127.0.0.1:XXXX/YYYY=/"
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=timings:reset
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=burst:100:50
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=state
```

## 条漫自动滚动的帧节奏（2026-11-29）

这台 Mac（M1 Pro，ProMotion）的屏幕是 **120 Hz**，每帧预算只有 8.3 ms，上面表里按 16 ms 统计其实偏宽。现在 `state` 里的 `frames` 会读取屏幕实际刷新率，另外给出：

- `overBudget`：build 或 raster 超过一帧预算的帧数；
- `droppedFrames` / `gapHistogram`：相邻两帧之间隔了几个刷新周期（一直在动画时，隔 n 个周期就是掉了 n − 1 帧）；
- `hitches`：每次掉帧的时间点，以及前后 100 ms 内的标记（比如某一页解码完成）。

调试命令 `speed:<px>` 可以直接设置条漫滚动速度。

测试：40 页 800×4000 的条漫（JPEG 和 PNG 各一份），100 px/秒和 600 px/秒，每次 30–60 秒。

| 情况 | 结果 |
|---|---|
| 窗口在**前台**，100 px/秒，60 秒 | 7616 帧里 7594 帧准时；去掉测量工具自己造成的停顿后，大约每分钟 1 次掉 2–3 帧，发生在 macOS 提交画面（`FlutterCompositorPresentLayers`）里，不在 App 的代码里 |
| 窗口在**后台**（被别的窗口挡住） | 约 8% 的帧会晚到：macOS 会降低被遮挡窗口的 vsync 频率和线程优先级。**测帧节奏时窗口必须在前台** |
| PNG 页（走 ImageIO） | 解码完成时主线程上没有明显的尖峰 |

注意：每次用 `getVMTimeline` 抓取 timeline 时，App 会卡 20–25 ms（VM 要锁住 timeline 缓冲区），所以 timeline 抓得越频繁，看到的掉帧越多。只统计帧节奏时不要开 timeline。

## 解码器对比（第 3 阶段：ImageIO 插件 vs Flutter 自带解码器）

同样的环境（profile 构建，解码目标是 1600×1200 物理像素），每个文件解码 10 次，取中位数。“ImageIO”这一列包括原生解码、转成 RGBA、经过平台通道传回来、生成 `ui.Image` 的全部时间。

| 测试文件 | 原图尺寸 | Flutter | ImageIO | 采用 |
|---|---|---|---|---|
| 普通漫画页 JPEG | 1400×2000 | **7.3 ms** | 26 ms | Flutter |
| 扫描页 JPEG | 1600×2300 | **18.5 ms** | 31 ms | Flutter |
| 照片 JPEG | 2000×2800 | 18.6 ms | **16.5 ms** | ImageIO（可以按 2 倍降采样） |
| 大尺寸扫描 JPEG | 4000×5600 | 60 ms | **26 ms** | ImageIO（按 4 倍降采样） |
| 带 EXIF 旋转的 JPEG | 2000×2800 | **8.9 ms** | 27 ms | Flutter |
| PNG | 2000×2800 | 105 ms | **86 ms** | ImageIO |
| HEIC | 2000×2800 | 48 ms | **35 ms** | ImageIO |
| AVIF | 2000×2800 | 77 ms | **61 ms** | ImageIO |
| JPEG XL | 2000×2800 | 58 ms | **48 ms** | ImageIO |
| TIFF | 2000×2800 | 29 ms | 32 ms | ImageIO（差距很小，见下文） |

结论和由此得出的规则（`lib/ui/page_decoder.dart` 里的 `chooseBackend`）：

- **普通漫画页的 JPEG 用 Flutter 自带解码器，它快 2–3 倍。** Flutter 用的 libjpeg-turbo 能在解码时直接按 5/8 之类的比例缩小；ImageIO 只能按 1/2、1/4、1/8 降采样。漫画页通常还不到显示尺寸的 2 倍，ImageIO 只能先解出原图再缩小，单是解码就要 20 多毫秒。
- **原图至少是显示尺寸 2 倍的 JPEG 用 ImageIO**（按 2/4/8 倍降采样），大图快一倍多。带 EXIF 旋转的 JPEG 仍然交给 Flutter，因为降采样那条路径不处理旋转。
- **PNG、HEIC、AVIF、JPEG XL 用 ImageIO**，都比 Flutter 快。在这台 macOS 27 上 Flutter 其实也能解 HEIC / AVIF / JXL，但不能保证每个 iOS / macOS 版本都能，所以统一交给 ImageIO。
- TIFF 两边差不多。为了在各个系统版本上都能保证支持，用 ImageIO。
- 如果 ImageIO 解码失败，而 Flutter 也认识这种格式（比如损坏的 JPEG 或 PNG），就再用 Flutter 试一次。
- 降采样（`kCGImageSourceSubsampleFactor`）只对 JPEG 有效：对 PNG / HEIC / AVIF / JXL，ImageIO 会忽略它，照样返回原图，后面再缩小反而更慢，所以插件只对 JPEG 走这条路径。

连续翻页（翻页规则同上，内存仍然只保留 7 页）：

| 书 | 实际用的解码器 | 6.7 页/秒 | 20 页/秒 |
|---|---|---|---|
| 60 张 4000×5600 的 JPEG | 全部 ImageIO（55 次解码） | 0 帧超过 16 ms | 0 帧超过 16 ms |
| 600 页普通漫画（cbz） | 全部 Flutter（55 次解码） | 0 帧超过 16 ms | 0 帧超过 16 ms |

在 iPhone 模拟器（iOS 27）上，JPEG、PNG、HEIC、AVIF、JXL、TIFF 都能正确显示。手机的解码目标更大（1206×2622），所以那张 2000×2800 的 JPEG 在手机上会交给 Flutter，规则按设备自动调整。

复现：打开任意一本书，然后执行
`dart run tool/debug_client.dart <vm-url> command cmd=bench:10:/path/to/file.heic`
