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
build/macos/Build/Products/Profile/image_viewer.app/Contents/MacOS/image_viewer /tmp/books/Big600.cbz
# 日志里会打印 "The Dart VM service is listening on http://127.0.0.1:XXXX/YYYY=/"
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=timings:reset
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=burst:100:50
dart run tool/debug_client.dart http://127.0.0.1:XXXX/YYYY=/ command cmd=state
```
