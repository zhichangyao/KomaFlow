<p align="center">
  <img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="128" alt="KomaFlow 图标">
</p>

<h1 align="center">KomaFlow（漫流）</h1>

<p align="center">
  会自己翻页的 Mac 漫画 / 图片阅读器。
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-orange.svg" alt="许可：PolyForm Noncommercial 1.0.0"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2012%2B%20%7C%20iOS%2015%2B-lightgrey.svg" alt="平台：macOS 12+ | iOS 15+">
  <img src="https://img.shields.io/badge/Flutter-3.47%2B-02569B.svg?logo=flutter" alt="Flutter 3.47+">
</p>

<p align="center"><a href="README.md">English</a> | <b>简体中文</b></p>

KomaFlow 像放幻灯片一样看漫画：按顺序自动翻页，条漫则自动往下滚动，播放中可以随时调速。支持`文件夹`和 `zip` / `cbz`，记住每本书读到哪里，几百页的书也一样流畅。名字里的コマ（koma）是日语的漫画分格，flow 是流动。

![双页显示和控制栏](docs/images/two-page.png)

![条漫模式](docs/images/webtoon.png)

## 功能

- **自动播放**：每页停留 0.5–30 秒。用 `+` / `-` 或滑块调速，对当前页立即生效。读到最后可以停止、从头开始或打开下一本。
- **条漫模式**：所有页连成一条，自动往下滚动（10–1000 px/秒）。随时可以用手滚动，松手后继续自动滚。按 `W` 让漫画铺满屏幕。
- **单页 / 双页显示**，支持左→右和右→左。双页时横图单独显示，封面也可以单独显示。
- **打开方式**：把文件夹或 zip / cbz 拖进窗口、点打开按钮，或在命令行里指定。支持 GBK 文件名的 zip。打开一个装着多卷的文件夹会从第一卷开始，“下一本”在各卷之间切换。
- **图片格式**：JPEG、PNG、GIF、WebP、BMP，以及通过系统 ImageIO 支持的 HEIC / HEIF、AVIF（macOS 13+）、JPEG XL（macOS 14+）、TIFF。
- **自然排序**：`2.jpg` 排在 `10.jpg` 前面。
- **记住进度**：每本书记住读到的页和显示模式。读完的书再次打开时从第一页开始。
- **流畅**：只按屏幕尺寸解码当前页附近的几页，500 页以上的书也不卡，内存不增长。
- **不打扰**：播放时屏幕不休眠；窗口最小化或隐藏时自动暂停。
- **iOS**（次要平台）：书架显示 App 文件夹里的书，点按区域和滑动翻页。

## 系统要求

macOS 12 或更高版本，Apple 芯片和 Intel 芯片的 Mac 都可以。

## 安装

1. 从 [Releases](https://github.com/zhichangyao/KomaFlow/releases/latest) 下载 `KomaFlow-<版本号>.dmg`。
2. 打开它，把 **KomaFlow** 拖到 **Applications（应用程序）** 上。
3. 打开 KomaFlow。第一次打开时 macOS 会提示无法验证这个 App，因为 KomaFlow 还没有用 Apple 开发者证书签名。点 **完成**，打开 **系统设置 › 隐私与安全性**，往下找到关于 KomaFlow 的提示，点 **仍要打开** 并确认。只需要做一次。（macOS 12：**系统偏好设置 › 安全性与隐私 › 通用**。）

想自己编译，见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 使用

1. 把文件夹或 zip / cbz 拖进窗口，或者点文件夹按钮（`⌘O`）。
2. 按 `空格` 开始自动播放；播放中用 `+` / `-` 调速。
3. 底部控制栏（移动鼠标就会出现）里可以切换单页、双页和条漫。设置（读到最后时、淡入淡出、预加载、阅读方向）在滑杆图标里。

也可以在终端里直接打开一本书：

```bash
/Applications/KomaFlow.app/Contents/MacOS/KomaFlow ~/Comics/某本漫画.cbz
```

### 快捷键

| 按键 | 作用 |
|---|---|
| `←` / `→` | 往左 / 往右翻页（跟随阅读方向） |
| `Shift` + `←` / `→` | 只移动一页（修正双页配对） |
| `空格` | 开始 / 暂停自动播放 |
| `+` / `-` | 调大 / 调小速度数值：翻页时是每页停留的秒数，条漫时是 px/秒 |
| `W` | 条漫：铺满宽度并全屏 / 恢复 |
| `F` / `Esc` | 全屏 / 退出全屏 |
| `Home` / `End` | 第一页 / 最后一页 |
| `⌘O` | 打开 |

### iOS

没有 App Store 版本；要在 iPhone 或 iPad（iOS 15 或更高）上用，需要用 Xcode 自己编译（见 [CONTRIBUTING.md](CONTRIBUTING.md)）。App 有自己的文件夹，在“文件”App 里显示为 **我的 iPhone › KomaFlow**。把 zip / cbz 或漫画文件夹放进去（用“文件”App、AirDrop 或 Mac 上的访达都可以），书架上就会出现；也可以在书架上点“导入 zip / cbz”。点屏幕左 / 中 / 右三个区域或左右滑动来翻页。

## 已知限制

- 动图（GIF / WebP / APNG）只显示第一帧。
- 不支持 rar / 7z，也不支持压缩包里再套压缩包。
- iOS 上的书要先复制进 App 的文件夹，不能直接打开 iCloud 云盘等位置的文件。
- zip 里的文件名不是 UTF-8 时按 GBK 读取，还不能手动选 Shift-JIS 等其他编码。
- “读到最后：停止 / 循环 / 下一本”只在自动播放时生效。

## 参与贡献

欢迎报告问题和提交 Pull Request。编译、测试和代码结构见 [CONTRIBUTING.md](CONTRIBUTING.md)（英文），各版本的变化见 [CHANGELOG.md](CHANGELOG.md)。

## 致谢

KomaFlow 的行为参考了 Windows 上的开源图片阅读器 [NeeView](https://github.com/neelabo/NeeView)（作者 neelabo，MIT 许可），尤其是幻灯片、双页显示、自然排序和预加载。本项目只借鉴了设计思路和行为，没有使用它的代码。感谢 NeeView 的作者和贡献者。

## 许可

KomaFlow 的源代码公开，采用 [PolyForm Noncommercial License 1.0.0](LICENSE)（非商业许可）：可以出于任何非商业目的使用、修改和分享，包括个人使用、学习、业余项目，以及学校、慈善机构和公共机构使用。**不允许商业使用。** 需要商业授权请在 [GitHub](https://github.com/zhichangyao) 上联系作者。以英文许可原文为准。

[`packages/imageio_decoder`](packages/imageio_decoder) 里的 ImageIO 插件采用 MIT 许可。

© 2026 zhichangyao
