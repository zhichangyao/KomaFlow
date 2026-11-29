# NeeView 功能参考规格

> 本文档记录从 NeeView 源码中读出的**行为与设计思路**，用来指导 `KomaFlow` 的独立实现。
> 只借鉴行为，不复制代码；文中没有任何 NeeView 源码片段，只有设置项名称、枚举名和默认值。

## 0. 来源与约定

| 项 | 值 |
|---|---|
| 仓库 | <https://github.com/neelabo/NeeView>（作者 neelabo 的官方仓库，非 fork） |
| 许可 | MIT |
| 版本 | 46.3（`NeeViewVersion.xml`） |
| 阅读的提交 | `686a43362dc4b3c9f2ea014240dbba2d0e9fbcaa`（2026-08-09） |
| 语言/框架 | C# / WPF（.NET） |

- 下文所有源码路径都相对于仓库里的主项目目录 `NeeView/NeeView/`。
- 术语：
  - **Book（书）**：一个文件夹或一个压缩包，里面的图片就是它的页。
  - **Page（页）**：一张图片（或视频、动图）。
  - **Frame（帧）**：一次显示在屏幕上的单位，包含 1 页或 2 页（双页模式）。翻页实际上是在帧之间移动。
- “按代码推断”表示源码里没有明说、但从逻辑能直接推出的行为。

---

## 1. 幻灯片（Slideshow，自动翻页）

### 1.1 设置项

配置类：`Config/SlideShowConfig.cs`

| 设置项 | 含义 | 默认值 | 范围 / 取值 |
|---|---|---|---|
| `SlideShowInterval` | 每页显示时间（秒） | **5.0** | 0.1 – 30.0，步进 0.1；最小强制 0.1 |
| `NextPageCommandName` | 计时到了执行哪个“下一页”命令 | `NextPage` | `NextPage`（按帧翻）/ `NextOnePage`（只走 1 页）/ `NextScrollPage`（先滚动，滚到底再翻页）/ `NextSizePage`（按指定页数翻） |
| `IsPrioritizeTime` | “时间优先” | **false** | 见 1.3 |
| `TimerResetGesture` | 哪些用户操作会让计时重新开始 | **`InputAction`** | `None` / `InputAction`（按键、鼠标点击、滚轮）/ `MouseMove`（在 InputAction 基础上再加鼠标移动） |
| `IsWaitAnimation` | 动图/视频播完一遍再翻页 | **false** | 见 1.5 |
| `IsAutoScroll` | 页面比窗口大时，在显示时间内自动滚完整页 | **true** | 见 1.6 |
| `IsTimerVisible` | 显示倒计时指示 | false | |
| `PageEndAction` | 幻灯片读到最后一页时的动作（覆盖普通阅读时的设置） | **`Loop`** | 见 1.7 |
| `PageMoveType` | 翻页过渡效果（覆盖普通阅读时的设置） | **`Fade`** | `Scroll` / `Fade` |
| `PageMoveDuration` | 过渡时长（秒，覆盖普通阅读时的设置） | **0.5** | 0.0 – 1.0 |

对比普通阅读（非幻灯片）时的默认值：`ViewConfig.PageMoveType = Scroll`，`ViewConfig.PageMoveDuration = 0.0`（瞬间切换）；`BookConfig.PageEndAction = None`。
也就是说，NeeView 在幻灯片时默认**循环 + 0.5 秒淡入淡出**，平时手动翻页默认**无动画 + 到头停住**。

- 开关命令：`ToggleSlideShow`，默认快捷键 **F5**（`Command/Commands/ToggleSlideShowCommand.cs`）。
- 导航面板里可以用滚轮调间隔，每格 **1.0 秒**，并吸附到整数秒（`SidePanels/Navigate/NavigateViewModel.cs` 的 `AddSlideShowIntervalTick`）。
- 设置页分成两组：基本设置，以及“覆盖普通设置”的一组（`PageEndAction` / `PageMoveType` / `PageMoveDuration`）（`Setting/SettingPageSlideshow.cs`）。

### 1.2 计时方式（普通模式，`IsPrioritizeTime = false`）

源码：`SlideShow/SlideShow.cs`

- 用一个周期计时器（自动重复），开始播放时记下起始时间，计数器从 1 开始，间隔为 `SlideShowInterval`。
- 每次计时到点就执行 `NextPageCommandName` 指定的命令；如果命令当前不可执行（比如还在加载），这一次就跳过。
- **只要显示的页面变了就重新计时**：用户手动翻页、跳页、或者换了一本书，都会让计时从 0 开始，新页面能完整显示一个间隔。
- 用户的输入操作（见 1.4）也会让计时重新开始。
- 停止播放时：取消正在进行的自动滚动，取消“等待动画”，停止计时器。
- 当前书被关闭（book 变为空）时自动停止播放。

### 1.3 “时间优先”（`IsPrioritizeTime = true`）

- 翻页时间点固定为 `起始时间 + n × 间隔`，每次都按这个绝对时间点算下一次要等多久（最少 1 毫秒），所以长时间播放也不会累积误差（适合配合音乐、定时展示）。
- 这个模式下：用户手动翻页**不**重置计时；用户输入**不**重置计时；“等待动画”**不**生效。
- 按代码推断的边界情况：播放中如果把间隔**调小**，新算出的时间点可能已经过去，于是计时器会以 1 毫秒的间隔连续翻好几页，直到追上新时间表。我们的实现要避免这个问题（见第 8 节）。

### 1.4 用户操作对计时的影响

源码：`SlideShow/SlideShowInput.cs`

| 操作 | 何时重置计时 | 额外效果 |
|---|---|---|
| 按键 | `TimerResetGesture` 为 `InputAction` 或 `MouseMove` | — |
| 鼠标按下 | 同上 | 取消正在进行的自动滚动 |
| 鼠标滚轮（含水平滚轮） | 同上 | 取消正在进行的自动滚动 |
| 鼠标移动 | 仅 `MouseMove` | — |

- “时间优先”模式下以上操作一律不重置计时。
- 这些操作**不会**暂停幻灯片，只会让当前页重新计时。真正停下来要用 F5 再按一次。

### 1.5 动图 / 视频等播完再翻（`IsWaitAnimation`）

- 适用范围：视频页面，以及动图（GIF / APNG / 动态 WebP。这三种动图支持默认都打开：`Config/ImageStandardConfig.cs`）。动图和视频都通过 `PageSelect/MediaControl/AnimatedMediaPlayer.cs` / `PageSelect/MediaControl/DefaultMediaPlayer.cs` 报告“播完一遍”的次数。
- 行为：计时到点时，如果当前页是动图/视频、开启了该选项、不是“时间优先”，并且它**还没播完过一遍**，那么这次先不翻页，改为等它第一次播完再翻。如果已经播完过一遍（比如动画很短、已经循环了好几次），就照常按时翻页。
- 结论：**显示时间 = max(间隔, 第一遍播放时长)**。等待期间计时器到点会被忽略。
- 默认是关的，所以默认情况下长动画/视频也会在 5 秒时被翻走。

### 1.6 幻灯片中的自动滚动（`IsAutoScroll`，默认开）

源码：`PageFrames/PageFrameBox.cs`（`AutoScroll`）、`PageFrames/PageFrameContext.cs`

- 当一帧比窗口大（例如放大显示、长图）时，显示这一帧的同时开始一段**线性**滚动动画：从“视图起点”滚到末尾，**时长等于幻灯片间隔**。
  - 左→右阅读时滚到右下角；右→左阅读时滚到左下角。
  - 间隔不超过 100 毫秒时不做自动滚动。
- 滚完的时候刚好计时到点，然后翻到下一帧。
- 鼠标点击或滚轮会取消这段滚动（1.4）。
- 自动滚动期间把图片缩放算法临时切成高质量平滑缩放，避免移动时闪烁（`ViewContents/ViewContentTools.cs`）。

### 1.7 读到最后一页时（`PageEndAction`）

枚举：`BookHub/PageEndAction.cs`；处理：`BookOperation/BookPageTerminator.cs`

用哪个设置：幻灯片播放中用 `SlideShowConfig.PageEndAction`（默认 `Loop`），否则用 `BookConfig.PageEndAction`（默认 `None`）。

| 值 | 行为 |
|---|---|
| `None` | 停在当前页。**幻灯片播放中**：自动停止幻灯片，并提示“幻灯片已停止”。手动阅读时：播放“无法移动”提示音，显示“已是最后一页 / 第一页”提示 |
| `Loop` | 往后翻就跳到第一页，往前翻就跳到最后一页。`BookConfig.IsNotifyPageLoop`（默认 false）控制是否提示“已循环” |
| `SeamlessLoop` | 无缝循环：最后一页后面直接接第一页，不触发“到头”事件（由页帧层处理，详见第 3 节） |
| `NextBook` | 打开书架（文件夹列表）中的下一本（往前则是上一本）。见下文 |
| `Dialog` | 弹窗询问：下一本 / 循环 / 停止。弹窗期间幻灯片暂停计时，关闭后恢复（重新计时） |

`NextBook` 的细节：
- 下一本 = 书架当前列表里（按当前排序）的下一项（`BookshelfFolderList.NextFolder` / `PrevFolder`）。书被“锁定”时不动作。
- 打开下一本后从哪一页开始由 `BookConfig.ResetNextBookPageMode` 决定（默认 **`Continue`**）：`Continue` 表示往后进入下一本时从第一页开始，往前进入上一本时从最后一页开始；`Reset` 表示总是从第一页开始；`None` 表示按该书记住的页码打开。
- 换书后，普通模式下幻灯片计时重新开始，继续播放。

### 1.8 其它相关细节

- `BookConfig.IsReadyToPageMove`（默认 **false**）：false 时翻页不等图片加载好，先显示灰色占位（`LoadingPageColor = #E0E0E0`）；true 时等显示准备好再翻页（全景模式下不生效）。这会影响幻灯片在慢速介质上的体验。
- 播放中不显示“忙碌”指示（`MainView/MainViewViewModel.cs`）。

---

## 2. 自动滚动（长图 / 条漫）

NeeView 没有“按固定速度持续往下滚”的条漫模式。和长图相关的有三种机制：

### 2.1 中键自动滚动（`ToggleAutoScroll`）

源码：`MouseInput/MouseInputAutoScroll.cs`、`Command/Commands/ToggleAutoScrollCommand.cs`、`Config/MouseConfig.cs`

- 这就是 Windows 上常见的“按一下鼠标中键，然后移动鼠标控制滚动方向和速度”。默认快捷键：**鼠标中键单击**。也支持长按模式（按住期间滚动，松开结束）。
- 速度 = 鼠标相对起点的偏移 × 0.02 × 灵敏度，单位是“像素 / 毫秒”，每个渲染帧按 `速度 × 帧间隔` 移动。
  - 死区：偏移换算后小于灵敏度值时速度为 0。
  - 上限：每个方向 16 像素 / 毫秒。
  - `AutoScrollSensitivity` 默认 **1.0**，范围 0.0 – 2.0。
- 结束：按 Esc 结束；`IsStopAutoScrollUponInteraction`（默认 **false**）为 true 时，任何点击、滚轮、按键（非重复）都会结束。
- 换书时：如果设了 `IsStopAutoScrollUponInteraction` 就结束，否则继续。
- 鼠标光标显示 8 个方向的滚动箭头。

### 2.2 幻灯片自动滚动

见 1.6：滚动的时长等于每页显示时间，速度由“页面超出窗口的长度 ÷ 间隔”决定，而不是一个可以直接设置的速度。

### 2.3 全景（连续）模式 + 滚动翻页

- `BookConfig.IsPanorama`（默认 **false**）：把各帧首尾相接排成一条连续的长带，这是 NeeView 里最接近条漫阅读的模式。
- `BookConfig.Orientation`（默认 **`Horizontal`**，可选 `Vertical`）：长带的排列方向。条漫用 `Vertical`。
- `BookConfig.FrameSpace`（帧间距，默认 -1，范围 -32 – 32）；`ContentsSpace`（双页之间的间距，默认 -1）。
- `NextScrollPage` / `PrevScrollPage` 命令（默认绑定**滚轮下 / 滚轮上**），参数在 `Command/CommandParameters/ScrollPageCommandParameter.cs`：
  - `Scroll`：每次滚动的距离占视口的比例，默认 **1.0**，范围 0.1 – 1.0。
  - `EndMargin`：离边缘多近时算“到底”，默认 **10** 像素。
  - `ScrollType`：滚动路线，默认 **`NType`**（先竖着滚完一列再换列，适合右→左的日漫），还有 `ZType` / `Diagonal` / `Horizontal` / `Vertical`。
  - `LineBreakStopTime`（换列时停顿，默认 0）、`LineBreakStopMode`（默认 `Line`）、`PagesAsOne`（把双页当一个整体滚，默认 false）。
- 滚动动画时长：`ViewConfig.ScrollDuration` 默认 **0.2 秒**。

### 2.4 对我们的启示

用户要的“条漫模式按设定速度连续往下滚、可以实时调速”在 NeeView 里没有直接对应的功能，需要我们自己设计：
- 速度单位建议用“像素 / 秒”（逻辑像素），按帧时间积分，速度改了下一帧就生效。
- 可以借鉴 2.1 的“每帧按 速度 × 帧间隔 移动”的做法，以及 2.3 的“连续长带 + 帧间距”布局。

---

## 3. 翻页：单页 / 双页、横图、阅读方向

### 3.1 单页 / 双页

源码：`Book/PageMode.cs`、`Config/BookSettingConfig.cs`、`Config/ConfigExtensions.cs`（`GetFramePageSize`）、`PageFrames/PageFrameFactory.cs`、`PageFrames/PageFrameContext.cs`、`Book/PagePosition.cs`、`Book/PageRange.cs`

| 设置项 | 含义 | 默认值 | 是否按书记忆 |
|---|---|---|---|
| `PageMode` | `SinglePage`（单页）/ `WidePage`（双页） | **`SinglePage`** | 是 |
| `IsSupportedWidePage` | 双页模式下横图单独占一帧（界面文字“横长页视为两页”） | **true** | 是 |
| `IsSupportedSingleFirstPage` | 双页模式下第一页单独显示（封面） | false | 是 |
| `IsSupportedSingleLastPage` | 双页模式下最后一页单独显示 | false | 是 |
| `IsSupportedDividePage` | 横图切成左右两半分别显示（**只在单页模式生效**） | false | 是 |
| `BookConfig.WideRatio` | 判定横图的宽高比阈值 | **1.0** | 否（全局） |
| `BookConfig.DividePageRate` | 切图时每一半占原图宽度的比例 | 0.5（界面范围 0.25 – 0.75） | 否 |
| `BookConfig.IsStaticWidePage` | “固定配对”：按页码固定两两配对 | false | 否 |
| `BookConfig.IsInsertDummyPage` | 单独显示的页旁边补一张空白页 | false | 否 |
| `BookConfig.IsInsertDummyFirstPage` / `IsInsertDummyLastPage` | 第一页 / 最后一页也补空白页 | false / **true** | 否 |
| `BookConfig.DummyPageColor` | 空白页颜色 | 白色 | 否 |

- 命令：`SetPageModeOne`（Ctrl+1）、`SetPageModeTwo`（Ctrl+2）、`TogglePageMode`。
- 每页内部分成两个“半页位置”（part 0 / part 1），帧覆盖的是一段位置范围。这样切图模式和双页模式可以共用一套坐标。

**一帧是怎么组成的**（双页模式，视频书除外。从当前位置出发，沿着翻页方向组帧）：
1. 第 1 张是横图，并且 `IsSupportedWidePage` 开着 → 这一帧只放它（普通单页帧，不补空白页）。
2. 开了“固定配对”，按页码它没有搭档 → 单独显示。
3. 取翻页方向上的下一张作为第 2 张；没有下一张（到书尾了）→ 第 1 张单独显示。
4. 第 2 张是横图（并且 `IsSupportedWidePage` 开着）→ 第 1 张单独显示，横图留到下一帧。
5. 开了封面设置，并且这两张里有第一页（或最后一页）→ 第 1 张单独显示。
6. 否则这两张组成一个对页。

第 2 – 5 步的“单独显示”在开了 `IsInsertDummyPage` 并且书至少有 2 页时，会补一张和原图同尺寸的空白页，补在阅读顺序的后面一侧（右→左时补在左边，左→右时补在右边）。

**判定横图**（`PageFramesMath/AspectRatioTools.cs`）：`宽 > 高 × WideRatio` 就算横图。默认阈值 1.0，所以只要宽比高大就算。用的是做完宽高比修正和裁切之后的尺寸；自动旋转不影响这个判断。

### 3.2 翻页步长

源码：`BookOperation/BookPageMoveControl.cs`、`PageFrames/PageFrameBox.cs`

- `NextPage` / `PrevPage`：**按帧移动**。新的一帧从当前帧的边缘之后开始，按 3.1 的规则重新组。所以双页模式一般一次走 2 页，碰到横图、封面或书尾时走 1 页。
- `NextOnePage` / `PrevOnePage`：只走 1 页。双页模式下对页整体平移一页（[2,3] → [3,4]），用来修正配对错位。默认没有绑定按键（鼠标手势 RL / LR）。
- `NextSizePage` / `PrevSizePage`：一次走 N 页（默认 10）。目标超出范围时停在首页或末页；只有本来就在首页或末页时，才会触发“到头”动作。
- `FirstPage`（Ctrl+→）/ `LastPage`（Ctrl+←）：跳到首页 / 末页。跳末页时**从后往前**组帧。
- **奇数页时配对和起点有关**：5 页的书从前往后读是 [0,1] [2,3] [4]，从末页往前读是 [3,4] [1,2] [0]。`IsStaticWidePage` 打开后，配对固定为 (0,1)(2,3)…（如果开了封面单独显示，就是 (0)(1,2)(3,4)…），页码滑块和跳页也会吸附到这些配对上。
- 没有单独的“步长”设置：步长完全由组帧规则和上面这几个命令决定。
- `BookConfig.IsPrioritizePageMove`（默认 true）在幻灯片播放时不生效。

### 3.3 横图切分（单页模式）

源码：`Book/PagePart.cs`、`PageFrames/PageViewSizeCalculator.cs`

- 开了 `IsSupportedDividePage` 后，一张横图算两帧，每帧显示一半。
- 每一半的宽度 = 原图宽 × `DividePageRate`，从各自的外侧边缘开始截取。所以比例大于 0.5 时两半会有重叠，小于 0.5 时中间会少一条。
- **先显示哪一半**：part 0 在左→右阅读时是左半边，在右→左阅读时是右半边。往后翻进这张图时先显示 part 0，往前翻进来时先显示 part 1。

### 3.4 阅读方向

源码：`Book/PageReadOrder.cs`、`PageFrames/PageFrameContent.cs`、`Command/CommandTools.cs`、`Command/CommandTable.cs`、`Config/CommandConfig.cs`、`PageSelect/PageSlider/PageSlider.cs`

- `BookReadOrder`：`RightToLeft` / `LeftToRight`，默认 **`RightToLeft`**，按书记忆。命令：`SetBookReadOrderRight` / `SetBookReadOrderLeft` / `ToggleBookReadOrder`。
- 首次启动的欢迎对话框会让用户选默认阅读方向。这个选择同时决定默认快捷键是哪一套（`CommandConfig.PresetPageReadOrder`）。
- **布局**：左→右时，对页里页码小的在左边；右→左时页码小的在右边。阅读方向还决定横图切分先显示哪一半（3.3）、幻灯片自动滚动往哪个方向滚（1.6）。
- **按键跟着阅读方向换**（重要）：
  - 默认按键是按右→左设计的：← 是下一页，→ 是上一页，↓ 是下一本，↑ 是上一本。
  - `CommandConfig.IsReversePageMove`（默认 **true**）：当页码滑块的方向和预设阅读方向不一致时，把“下一页 / 上一页”这一对命令互换执行。滑块方向 `SliderConfig.SliderDirection` 默认是 `SyncBookReadDirection`（跟着当前书的阅读方向）。
  - 结果：打开一本左→右的书时，**→ 自动变成下一页**，← 变成上一页。用户的直觉是“按哪边的方向键就往哪边翻”。
  - 每个命令可以单独关掉这个互换（参数 `IsReverse`，默认 true）。滚轮和水平滚轮另有开关：`IsReversePageMoveWheel` 默认 false，`IsReversePageMoveHorizontalWheel` 默认 true。
  - 没有“总是往左翻”“总是往右翻”这样的命令，只有“下一页 / 上一页”加上这个互换。

### 3.5 对页的缩放与对齐

源码：`PageFrames/ContentSizeCalcurator.cs`、`PageFrames/PageFrame.cs`、`Config/ViewConfig.cs`

- `BookConfig.WidePageStretch`（默认 **`UniformHeight`**）：先把两页调成同样的高度，按较高的那页为准；`UniformWidth` 是把两页调成两者的平均宽度；`None` 是不调。
- 调好之后，两页合成一个整体（宽 = 两页宽 + 间距，高 = 较高的那页），再按 `ViewConfig.StretchMode`（默认 **`Uniform`**，即整体放进窗口）缩放。`AllowStretchScaleUp` / `AllowStretchScaleDown` 默认都是 true（允许放大，也允许缩小）。
- `WidePageVerticalAlignment`（默认 `Center`）：两页高度不一样时怎么上下对齐。
- `ContentsSpace`（两页之间的间距，默认 -1，也就是重叠 1 像素，用来消除接缝）。
- 全景模式下，`Uniform` 会变成“适应高度”（横向排列时）或“适应宽度”（纵向排列时）。

### 3.6 “到头”时的行为

见 1.7。补充两点：
- `SeamlessLoop` 是页帧层面的无缝循环：最后一页后面直接接第一页，对页也可以把末页和首页拼在一起（视频书除外）。
- `NextBook` 的“下一本”是书架列表在当前排序下的相邻一项（书架默认按文件名排序），会跳过系统项。列表到头**不循环**（随机排序时除外）；没有下一本时播放提示音并显示“没有下一本”。`BookshelfConfig.IsCruise`（默认 false）打开后，会按深度优先遍历整个目录树，进入子文件夹，读完再回到上级（`SidePanels/Bookshelf/FolderList/FolderList.cs`、`SidePanels/Bookshelf/FolderList/FolderNode.cs`）。

### 3.7 每本书的设置与全局默认值

源码：`Book/BookMemento.cs`、`BookMemento/BookMementoCollection.cs`、`Config/BookSettingPolicyConfig.cs`、`BookSetting/BookSettingPolicyConfigExtensions.cs`、`BookHub/BookMementoTools.cs`

- 按书记忆的字段：当前页、`PageMode`、`BookReadOrder`、四个 `IsSupported*`、`IsRecursiveFolder`、`SortMode` 和随机种子、`AutoRotate`、`BaseScale`、`EffectProfileId`。
- 只有在历史记录或书签里的书才保留这些记录。
- `BookConfig` 里的设置都是全局的，不按书记忆，比如 `WideRatio`、`DividePageRate`、`IsStaticWidePage`、空白页、`WidePageStretch`、`PageEndAction`。
- 另有一份“默认书设置”（`Config.BookSettingDefault`），打开书时按 `BookSettingPolicy` 决定每一项从哪里取（见第 6 节）。
- 启动时恢复上次打开的书或重新加载时，不走这个规则，直接用保存的状态。`SetDefaultPageSetting` 命令把默认设置套用到当前书。

---

## 4. 页面排序与自然排序

### 4.1 排序模式

枚举：`Book/PageSortMode.cs`；排序实现：`Book/BookPageSort.cs`、`Book/PageComparer.cs`；压缩包条目排序：`Archiver/EntrySort.cs`

| 模式 | 规则 |
|---|---|
| `FileName` / `FileNameDescending` | 先比目录名，再按 `FolderSortOrder` 放子文件夹，再比文件名（都用自然排序） |
| `FileType` / `FileTypeDescending` | 按扩展名（逐字节比较），再按文件名 |
| `TimeStamp` / `TimeStampDescending` | 按修改时间，再按文件名 |
| `Size` / `SizeDescending` | 按文件大小，再按文件名 |
| `Random` | 随机；用一个种子保证同一本书再打开时顺序一致 |
| `Entry` / `EntryDescending` | 按“登记顺序”，**只对播放列表有效** |

- 书的默认排序设置是 `Entry`（`Config/BookSettingConfig.cs`），但打开普通文件夹或压缩包时，`Entry` 会被自动换成 **`FileName`**（`Book/BookSourceFactory.cs` 的 `ValidatePageSortMode`）。所以**实际默认就是按文件名自然排序**。
- `BookConfig.FolderSortOrder`（默认 **`First`**）：书里还有子文件夹或子压缩包时，把它们排在图片前面（`First`）、后面（`Last`），或者混在一起排。
- 文件名比较是**按路径分段**做的：先比父目录（逐段自然排序），再比文件名；段都相同时段数少的排前面。所以同一子目录里的页总是连在一起（`Book/PageComparer.cs`）。
- 书页排序用的是稳定排序，比较结果相同的页保持原来的收集顺序。另外，压缩包条目列表的排序（`Archiver/EntrySort.cs`）在名字相同时还会再比修改时间，最后比条目 ID。
- `Random` 的种子保存在每本书的记录里（`Book/BookMemento.cs` 的 `SortSeed`）。`ResetNextBookPageMode` 的取值是 `None` / `Reset` / `Continue`。

### 4.2 字符串比较方式

源码：`System/NaturalSort.cs`；配置：`Config/SystemConfig.cs` 的 `StringComparerType`

| 值 | 说明 |
|---|---|
| `Ascii` | 逐字节比较（区分大小写，`10` 排在 `2` 前面） |
| `Native`（**默认**） | 调用 Windows 资源管理器使用的系统函数 `StrCmpLogicalW` |
| `Natural` | NeeView 自己实现的自然排序（下一节） |

Mac 上没有 `StrCmpLogicalW`。Finder 用的是 `localizedStandardCompare`，规则和它接近。我们需要在纯 Dart 里自己实现一套。

### 4.3 NeeView 自研自然排序的规则（`Natural`）

源码：`NeeView/Text/NaturalComparer.cs`、`NeeView/Text/StringTokenParser.cs`、`NeeView/Text/StringToken.cs`、`NeeView/Text/StringNormalizeParser.cs`、`NeeView/Text/KanaEmbedded.cs`

1. **先规范化每个字符**：半角片假名转全角；平假名转片假名；全角英文数字转半角；转大写（不区分大小写）；浊点、半浊点和前一个假名合成一个字符。
2. **切成记号**：连续数字合成一个“数字记号”；数字之间的 `.` 会把它们连成多段数字（例如 `1.2.3` 是一个三段的数字记号，像版本号）；其他字符各自是一个记号。
3. **逐个比较记号**：
   - 两边都是数字记号：逐段比较数值；某一段不同就决定结果。如果段数不同，段数少的排前面。数值完全相同时再逐个比较原始字符，所以 `01` 排在 `1` 前面（`'0'` < `'1'`）。
   - 否则比较首字符：两个都是汉字时，汉字数字按 `〇零一壱二弐三参四肆五伍六陸七漆八捌九玖十拾什上前中下後` 的顺序排（所以“上、中、下”和“前、後”能排对），其他汉字按当前区域设置比较；其他字符用系统的逻辑比较。
4. 一边的记号先用完，短的排前面。全部相同时，退回按区域设置做普通字符串比较，保证结果确定。

按代码推断的结果：`1.5` 会排在 `1.10` 前面（按版本号理解，不按小数理解）；`第2話` 排在 `第10話` 前面；`a` 和 `A` 视为相等（之后才由最终比较决定先后）。

### 4.4 对我们的启示（自然排序的单元测试用例建议）

- `1, 2, 10`（基本要求）；`001, 01, 1`（前导零）；`img2.jpg, img10.jpg`；`a1b2, a1b10`；
- 大小写：`A2, a10`；全角数字：`２, 10`；`上, 中, 下`；
- 多段数字：`1.5, 1.10`；扩展名：`page1.png, page1.jpg`（同名时结果要稳定）；
- 子目录：`ch2/01.jpg, ch10/01.jpg`。

---

## 5. 预加载与缓存策略

### 5.1 设置项

源码：`Config/PerformanceConfig.cs`、`Config/ImageResizeFilterConfig.cs`

| 设置项 | 含义 | 默认值 |
|---|---|---|
| `PreLoadSize` | 预加载多少**页**（不是帧），最少 1 | **5** |
| `CacheMemorySize` | 页面缓存的内存预算（MB）。上限取（物理内存 − 2 GB）和（物理内存 / 2）中较大的一个。界面说明写着“这只是参考值，实际用量可能超出” | **200** |
| `JobWorkerSize` | 后台加载线程数，范围 1 – max(4, CPU 核数) | **4** |
| `MaximumSize` | 最大图片尺寸，每边至少 1024 | **4096 × 4096** |
| `IsLimitSourceSize` | 比 `MaximumSize` 大的图在加载时先缩小 | false |
| `ImageResizeFilterConfig.IsResizeFilterEnabled` | 按显示尺寸重新采样解码 | **false** |
| `PreExtractSolidSize` | 固实压缩包后台全部解压时，最多占多少内存（MB，所有压缩包共用） | 1000 |
| `IsLoadingPageVisible` | “下一页加载好之前继续显示当前页” | true（**46.3 里没有任何代码读取它，实际不起作用**） |

### 5.2 预加载窗口

源码：`BookPageLoader/BookPageLoader.cs`、`PageFrames/PageFrameContainerVisiblePageWatcher.cs`

- **方向**：比较新旧两次可见范围的页码，新的在后面就是 +1（往后翻），否则是 −1。阅读方向（左右）不影响它。
- **每一轮加载的顺序**：
  1. 当前可见的页（等到原始数据读进来）；
  2. 翻页方向上的下一帧；
  3. 反方向的上一帧；
  4. 继续沿翻页方向加载，直到页数达到 `PreLoadSize`；
  5. 预算还有剩余，就分给反方向（比如快到书尾时，前面没页了，剩下的预算就分给后面）。
- 默认效果：**前面大约 5 页，后面 1 帧**。
- 预加载的页不只是读出字节，**也会提前解码好**，可以直接显示。
- 如果同样的请求（范围、方向、数量都一样）正在执行，新的就直接丢掉；重新排版期间暂停加载，排完后再执行最后一个请求。
- 边界情况：双页的一帧算 2 页，所以一帧可能会超出预算；预加载在书尾停止，内存预算满了也会提前停止（5.3）。按代码推断，第 5 步的剩余预算计算只减去了第 4 步的数量，所以反方向可能比预期多加载 1 帧。

### 5.3 内存预算与释放

源码：`Book/BookMemoryService.cs`、`Page/MemoryPool.cs`、`Page/PageContent.cs`、`Picture/Picture.cs`、`System/MemoryControl.cs`

- 所有页共用一个内存池，按页统计两类数据：
  - **原始数据**：从压缩包里读出的图片字节。磁盘上的普通文件记 0（需要时可以从磁盘重新读），后台预解压的条目也记 0（5.5 单独管理）。
  - **解码后的位图**：按 每像素位数 × 宽 × 高 / 8 计算。矢量图（如 SVG）固定记 1 MB，动图和视频记 0。
- 每页有一个状态：`None` / `Ahead`（在预加载范围里）/ `View`（正在显示）。`Ahead` 和 `View` 的页**锁定，不会被释放**。每一轮加载开始时先把所有页重置为 `None`，再把新的可见页和预加载页锁上。
- **按距离释放，不是 LRU**：每次要预加载一帧之前，以这一帧为中心检查内存池。超过预算时依次释放：先释放**反方向**（已经看过的那一侧）里离得最远的未锁定页，再释放**前方**最远的未锁定页。降到预算以下，或者碰到锁定的页就停止。
- 释放一页时，原始字节和解码后的位图一起丢掉，只保留尺寸等元数据（之后用来排版和占位）。
- 清理之后内存池还是满的，这一轮预加载就停止。正在显示的页不受预算限制。
- **离开预加载范围的页不会马上释放**，要等到内存超出预算才释放。这一点和我们的需求不同（见第 8 节）。
- 解码时内存不足：释放所有未锁定的页，强制做一次垃圾回收，然后重试一次。
- 缩略图另有上限：页缩略图 100、书缩略图 200（`ThumbnailPageCapacity` / `ThumbnailBookCapacity`）。数量到上限的 150% 时开始清理（先清掉无效的）；清完还在 120% 以上，就删掉最旧的，降到上限（`Thumbnail/ThumbnailPool.cs`）。

### 5.4 加载任务调度

源码：`JobEngine/JobCategory.cs`、`JobEngine/JobScheduler.cs`、`JobEngine/JobEngine.cs`、`JobEngine/JobWorker.cs`、`ViewContents/ViewContentLoadQueue.cs`

| 任务 | 优先级 |
|---|---|
| 当前显示页的内容 | 10 |
| 预加载页的内容 | 8 |
| 页缩略图 | 5 |
| 书缩略图 | 0 |

- 队列按优先级从高到低执行；同一个请求方内部按列表顺序执行。
- 每个工作线程都是专用线程。线程数大于 2 时，有 2 个“主线程”**只处理当前显示页**（优先级 ≥ 10），使用普通线程优先级；其余线程处理预加载和缩略图，使用低于普通的线程优先级。所以预加载永远不会抢占当前页。
- **快速翻页时的取消**：每次新请求会整体替换掉这个请求方原来的任务列表。新列表里没有的旧任务，不管是在排队还是已经在执行，都会被取消；新旧列表都有的同一页任务会被沿用，不会重新开始。被取消的页回到“未加载”状态，之后再重新加载。
- 当前显示页的解码在显示层做：同时最多一个在解码，再加一个等待中的请求，新请求会覆盖等待中的那个（只保留最新的）。
- 相关设置：`IsPrioritizePageMove`（默认 true，幻灯片中不生效）为 false 时，当前帧还没加载完就忽略翻页操作；`IsReadyToPageMove` 见 1.8。还没加载好的页先显示占位：灰色背景（视频是 #101010），加上页名和一个转圈的进度指示。

### 5.5 解码尺寸

源码：`ViewContents/BitmapViewContentSize.cs`、`Picture/Picture.cs`、`Picture/PictureInfo.cs`、`PictureSource/PdfPictureSource.cs`

- **默认按原图尺寸解码**（缩放过滤器默认关闭）。
- 打开缩放过滤器后，按屏幕上实际的像素尺寸（排版尺寸 × 缩放倍数 × DPI）解码，默认用 Lanczos 插值，可选锐化。放大时最多放到（原图尺寸和 `MaximumSize` 中较大的那个）。显示尺寸变了就重新解码；尺寸和过滤器设置都没变就不重做。
- `IsLimitSourceSize` 打开后，超过 `MaximumSize` 的图在加载时就缩小，信息面板里尺寸后面会加一个 `*`。
- `ImageDotKeep`（默认关，阈值 1.0）：显示尺寸 ≥ 原图 × 阈值时，直接用原图尺寸（保持像素清晰）。
- PDF：按显示尺寸渲染，但最小是 `Pdf.RenderSize`（默认 1920 × 1080）。
- 页面尺寸还不知道的时候，先用上一张加载好的页的尺寸占位（一开始是 480 × 640），减少画面跳动。

### 5.6 压缩包

源码：`Archiver/ZipArchive.cs`、`Page/ArchiveEntryStreamSource.cs`、`Archiver/PreExtractMemory.cs`、`Archiver/SevenZipHybridExtractor.cs`、`Archiver/ArchiveManager.cs`、`Book/BookSource.cs`

- **zip：按需读取**。每次需要某一页时打开 zip，把这个条目复制到内存里。这些字节就是这一页的原始缓存，计入 `CacheMemorySize`。
- 7z / RAR（非固实）：同样按需把单个条目解压到内存。
- **固实 7z / RAR**：第一次请求条目时，就在后台把整个压缩包解压出来（“事前展开”），请求方只等自己要的那个条目。解压出的条目放在内存里，超出 `PreExtractSolidSize` 后改为写临时文件。
- 后台解压只在这个压缩包属于当前打开的书时进行（引用计数）。关闭书时取消解压，丢弃内存里的数据，临时文件保留。
- 压缩包里套的压缩包：先解压到临时文件再打开；临时文件缓存保留最近 5 个；被取消的解压保留 1 秒，以防马上又被请求。打开过的压缩包用弱引用缓存，修改时间、大小都没变就复用。
- 压缩包里的视频总是解压到临时文件，因为播放器需要文件路径。

### 5.7 动图与视频

源码：`Page/AnimatedImageChecker.cs`、`Config/ImageStandardConfig.cs`、`ViewContents/ViewContentMediaPlayer.cs`

- 是不是动图**看文件内容**：GIF 看是否有多帧；PNG 看 `IDAT` 之前是否有 `acTL` 块；WebP 看是否有带动画标记的 `VP8X` 块。不是动图就按普通静态图处理。
- 动图：缓存原始字节，只解码第一帧（用来取颜色和尺寸信息）。播放时解码出的帧**不计入内存预算**。界面说明提醒，很长的动图可能导致内存问题。
- 视频：默认不作为页显示（`Media.IsMediaPageEnabled` 默认 false），而是当作一本书打开。只有页面可见时才播放，开始前延迟 0.5 秒；预加载视频页时只取元数据和临时文件，不解码画面。

---

## 6. 阅读进度（记住看到第几页）

源码：`Book/BookMemento.cs`、`Book/Book.cs`（`SetStartPage`）、`BookHub/BookHub.cs`、`BookHub/BookMementoControl.cs`、`Config/HistoryConfig.cs`、`Config/BookSettingPolicyConfig.cs`、`BookSetting/BookSettingSelectMode.cs`

- **按页面的文件名记录，不按页码**：每本书的记录里，当前页保存为条目名（字符串）。再打开时按名字找这一页；找不到（文件被删除或改名）就从第一页开始，并记下“没找到起始页”。好处是书里增删文件或者换了排序方式，也能回到同一张图。
- 每本书的记录里除了当前页，还保存了这本书自己的页面模式、阅读方向、横图设置、排序、是否包含子文件夹等。
- 打开一本书时各项设置从哪来，由 `BookSettingPolicy` 决定，每项可选：`Default`（用默认值）/ `Continue`（沿用上一本的值）/ `RestoreOrDefault`（有记录就恢复，否则用默认值）/ `RestoreOrContinue`。默认值：页码、页面模式、阅读方向、排序等都是 **`RestoreOrDefault`**。
- 页码还有一个额外选项 `RestoreOrDefaultReset`：如果上次已经读到最后一页（双页模式下是最后两页），这次就从第一页开始。默认不用这个选项。
- 什么时候记入历史：
  - `IsSaveHistory` 默认 true；
  - `HistoryEntryPageCount` 默认 0：新书翻过多少页之后才记入历史（0 表示打开就记）；已经在历史里的书，翻一页就会更新；
  - `HistoryEntryPlayTime` 默认 10 秒：视频播放多久才记入历史；
  - `IsInnerArchiveHistoryEnabled`（压缩包里套的压缩包也记）默认 true；
  - `LimitSize` 默认 -1（不限条数）。

---

## 7. 默认快捷键（和 MVP 有关的部分）

源码：`Command/Commands/*.cs` 构造函数里的 `ShortcutKey` / `TouchGesture`

| 命令 | 默认绑定 |
|---|---|
| `NextPage`（下一页） | **←**、鼠标左键单击；触摸 `TouchL1`、`TouchL2`（屏幕左侧区域） |
| `PrevPage`（上一页） | **→**、鼠标右键单击；触摸 `TouchR1`、`TouchR2`（屏幕右侧区域） |
| `ToggleSlideShow` | F5 |
| `ToggleFullScreen` | F11 |
| `NextScrollPage` / `PrevScrollPage` | 滚轮下 / 滚轮上 |
| `ToggleAutoScroll` | 鼠标中键 |
| `FirstPage` / `LastPage` | Ctrl+→ / Ctrl+← |
| `NextBook` / `PrevBook` | ↓ / ↑ |
| `SetPageModeOne` / `SetPageModeTwo` | Ctrl+1 / Ctrl+2 |
| `NextOnePage`、`NextSizePage`（默认 10 页）、`TogglePageMode`、`ToggleBookReadOrder` | 默认没有绑定按键 |

注意：NeeView 默认阅读方向是右→左（日漫），所以默认 **← 是“下一页”**。打开左→右的书时，按键会自动左右互换（见 3.4）。

---

## 8. 和我们需求的差异、建议放进第一版的功能

### 8.1 和 NeeView 有意不同的地方

| 方面 | NeeView 的做法 | 我们的做法（建议） | 原因 |
|---|---|---|---|
| 播放中调速 | 新间隔从**下一页**开始生效（当前这页仍按旧间隔倒计时） | **立即生效**，当前页按新设置重算剩余时间（规则待定，见 8.3 Q1） | 用户的核心需求 |
| 时间优先模式 | 可选项；调小间隔时可能连翻好几页 | 不做成选项。内部始终用单调时钟（`Stopwatch`）计时，不用周期计时器累加，所以没有累积误差，调速也不会连续翻页 | 简化，避开边界问题 |
| 用户操作重置计时 | 任何按键、点击、滚轮都会重置计时 | 只有“显示的页变了”才重置（手动翻页、跳页、换书） | 播放中按 `+`/`-` 调速不应该让当前页重新计时 |
| 开始 / 暂停 | F5 | 空格；另外窗口最小化或 App 进后台时自动暂停 | 需求 |
| 防休眠 | 没有 | 播放（翻页或条漫滚动）期间用 `wakelock_plus` 防止休眠 | 需求 |
| 条漫自动滚动 | 没有“固定速度持续滚动”，只有中键滚动、幻灯片按间隔平移、全景模式 | 纵向连续长带 + 按设定速度（像素/秒）滚动，每帧按“速度 × 帧间隔”推进，调速下一帧就生效 | 需求；布局借鉴全景模式 |
| 离开预加载范围的页 | 不马上释放，要等内存超出预算才释放 | **离开窗口就释放**（`ui.Image.dispose()` 并从缓存中移除），内存预算只作为第二道保险 | 需求；Flutter 的图片缓存不会自动知道哪些页已经离开窗口 |
| 解码尺寸 | 默认按原图尺寸 | **始终按显示尺寸解码**（`ResizeImage` / `cacheWidth`，按 视口 × devicePixelRatio 计算），窗口尺寸变化时防抖之后再重新解码 | 需求；500 页以上的漫画如果按原图解码，内存吃不消 |
| 排序比较 | Windows 系统函数，或 NeeView 自研算法 | 纯 Dart 实现自然排序，规则见 4.3 / 4.4 的简化版，结果尽量和 Finder 一致 | 跨平台，`core` 层不依赖 Flutter |
| 阅读进度 | 按页面文件名记录 | **一样**：按书内相对路径记录，找不到就从第一页开始 | 增删文件或换排序后仍能回到原来那页 |

### 8.2 建议放进第一版（MVP）的功能

按第 2 阶段的验收标准，并参考 NeeView 的行为：

**打开与排序**
- 打开文件夹、zip、cbz（支持拖进窗口）。zip 按需读取单个条目（和 NeeView 一样），在 isolate 里读取目录和解压。
- zip/cbz：包内所有图片（包括子目录里的）都算这本书的页，按路径分段排序，同一目录的页连在一起（很多压缩包里面还套了一层文件夹）。
- 文件夹：只收文件夹里直接放着的图片；子文件夹和子压缩包当作别的书，“下一本”会走到它们（类似 NeeView 默认 `IsRecursiveFolder = false`）。见 8.3 Q12。
- 只做“文件名自然排序”一种排序。规则：大小写不敏感；全角数字转半角；连续数字按数值比较；数值相同再比原始字符（`01` 排在 `1` 前面）；最后用原始字符串兜底，保证结果确定。暂不做假名规范化和汉字数字。

**显示与翻页**
- 单页 / 双页（`PageMode`，按书记忆）。
- 双页规则沿用 3.1：横图（宽 > 高）单独占一帧、书尾不够一对时单独显示，外加“首页单独显示”开关。
- `NextPage` / `PrevPage` 按帧移动；外加一个“只移动一页”的操作，用来修正配对错位（快捷键待定）。
- 阅读方向左→右 / 右→左（按书记忆）。对页里的左右位置按 3.4 的规则。方向键映射见 8.3 Q5。
- 对页缩放沿用 `UniformHeight`：两页先调成同样高度，再整体放进窗口。
- 第一版不做：横图切半、空白页填充、固定配对、无缝循环、对话框式“到头”动作。翻页过渡动画见 8.3 Q9。

**自动播放（核心）**
- 空格开始/暂停；滑块和 `+`/`-` 实时调速（8.3 Q1、Q2）。
- 计时规则：每页显示时间 = 当前设置值；显示的页变了（手动翻页、跳页、换书）就重新计时；页还没加载完时，计时从**页面显示出来**开始算（避免慢盘上图还没出来就被翻走。NeeView 默认不等待，这里我们比它更进一步）。
- 读到最后：停止 / 循环 / 下一本（8.3 Q4）。“下一本”= 当前书所在目录里按自然排序的下一个文件夹、zip 或 cbz，从第 1 页开始打开；没有下一本时停止，并给出提示。
- 防休眠；窗口最小化或 App 进后台时自动暂停，回来后**不自动恢复**（待确认，见 Q4）。

**条漫模式**
- 纵向连续排列，宽度适应窗口，页间距 0。
- 按设定速度（像素/秒）连续向下滚动，空格开始/暂停，滑块和 `+`/`-` 实时调速。滚到底时的动作复用“读到最后”的设置。
- 用户手动滚动时的行为见 8.3 Q8。

**进度与快捷键**
- 记住每本书看到的页（按书内路径），下次打开时跳回去。
- 快捷键：←/→ 翻页、空格 播放/暂停、`+`/`-` 调速、F 全屏切换、Esc 退出全屏。iOS：左 / 中 / 右三块点击区域，加上左右滑动。

**性能**
- 预加载窗口：前方 N 页、后方 M 页，都可以配置。建议默认前方 4 页、后方 2 页（NeeView 是前方 5 页、后方 1 帧；自动播放主要往前翻，所以前方多一些）。
- 加载顺序：当前页 → 前方紧邻的一帧 → 后方紧邻的一帧 → 前方其余 → 后方其余。快速翻页时取消已经不需要的请求（照搬 NeeView 的“整体替换任务列表”思路）。
- 当前页的解码请求优先于预加载，同时只解码少量几张，避免占满 CPU。
- 离开窗口的页立即释放；另设一个解码位图总内存上限（例如 512 MB）作为保险。

**以后的版本（第一版不做）**
- 幻灯片里大图按间隔自动平移（1.6）；等动图/视频播完再翻（1.5）；
- 横图切半（3.3）；空白页填充；固定配对；`NextOnePage` 之外的跳页命令；
- 其它排序方式（时间、大小、随机）；假名规范化和汉字数字排序；
- rar / 7z、压缩包嵌套；书架和历史面板；
- 第 3 阶段：ImageIO 原生解码（HEIC / AVIF / JXL）。

### 8.3 需要你决定的问题

每个问题都附了我的建议。如果你同意，回复“都按建议”就行。

| # | 问题 | 选项 | 我的建议 |
|---|---|---|---|
| Q1 | 播放中调速时，当前页已经显示了一段时间，剩余时间怎么算？ | (a) 当前页总时长按新值算：剩余 = 新值 − 已显示时间，已经超过就立刻翻页；(b) 按比例：倒计时的进度百分比不变；(c) 用新值从头开始倒计时 | **(a)**，含义最直接：“每页显示时间就是滑块上的值” |
| Q2 | 翻页速度怎么表示？范围、默认值、`+`/`-` 的步长？ | 秒/页 或 页/分钟 | **秒/页**，范围 0.5 – 30 秒，默认 5 秒（和 NeeView 一样），步长 0.5 秒 |
| Q3 | 条漫滚动速度怎么表示？默认值、步长？ | 像素/秒 或 “屏/分钟” | **像素/秒（逻辑像素）**，范围 10 – 1000，默认 100，`+`/`-` 每次 ±10% |
| Q4 | “读到最后”默认选哪个？进后台自动暂停之后，回来要不要自动继续播放？ | 停止 / 循环 / 下一本；自动继续 / 不自动继续 | 默认 **停止**；回来**不自动继续**，需要按空格继续 |
| Q5 | 方向键怎么映射？ | (a) 按画面方向：← 永远往左翻（右→左阅读时 ← 是下一页）；(b) 固定：→ 永远是下一页 | **(a)**，和 NeeView 默认行为一致，看日漫时很直观 |
| Q6 | 新打开的书默认用哪个阅读方向？ | 左→右 / 右→左 | 你主要看哪类漫画？日漫一般右→左，国漫和条漫一般左→右 |
| Q7 | 已经读完（停在最后一页）的书，再次打开时怎么办？ | 回到最后一页 / 从第一页开始 | **从第一页开始**（相当于 NeeView 的 `RestoreOrDefaultReset`） |
| Q8 | 条漫自动滚动中，用户用触控板或滚轮手动滚动时怎么办？ | (a) 暂停自动滚动；(b) 手动滚动优先，松手后按原速度继续 | **(b)**，方便往回看一眼再继续 |
| Q9 | 自动播放翻页时要不要过渡动画？ | 无 / 淡入淡出（NeeView 幻灯片默认淡入淡出 0.5 秒） | 第一版做成**可选的淡入淡出，默认关闭** |
| Q10 | 双页模式下“首页单独显示”默认开还是关？“只移动一页”用哪个快捷键？ | 开 / 关；例如 `Shift+←/→` | 默认**关**（和 NeeView 一样）；`Shift+←/→` |
| Q11 | `LICENSE` 里的版权人写什么名字？ | 你的名字、昵称或 GitHub 用户名 | 需要你给出 |
| Q12 | 打开的文件夹里没有图片、只有子文件夹（比如“系列/第1卷/…”）时怎么办？ | (a) 提示“没有图片”；(b) 自动打开第一个子文件夹或子压缩包；(c) 把所有子文件夹的图片合成一本 | **(b)**，之后的“下一本”就在这些卷之间切换 |

### 8.4 已确认的决定（2026-11-29）

除 Q6、Q11 外全部按 8.3 的建议执行：

| # | 决定 |
|---|---|
| Q1 | 播放中调速：当前页总时长按新值算，剩余 = 新值 − 已显示时间；已经超过就立刻翻页 |
| Q2 | 翻页速度用“秒/页”：范围 0.5 – 30 秒，默认 5 秒，`+`/`-` 步长 0.5 秒。`+`/`-` 调的是**显示出来的数字**：`+` = 每页多停 0.5 秒（变慢），滑块往右也是秒数变大（2026-11-29 修改：原来 `+` 是“加快”，秒数反而变小，不直观） |
| Q3 | 条漫速度用“逻辑像素/秒”：范围 10 – 1000，默认 100，`+`/`-` 每次 ±10%（`+` 让数字变大，即变快） |
| Q4 | “读到最后”默认**停止**；进后台或最小化后自动暂停，回来后**不自动继续** |
| Q5 | 方向键按画面方向：← 往左翻，→ 往右翻（右→左阅读时 ← 是下一页） |
| Q6 | 阅读方向默认 **左→右**。2026-11-29 修改：阅读方向改成**一个全局设置**，所有书都用它，在设置里修改、立即生效；不再每本书单独记住方向，控制栏上的方向按钮去掉了（显示模式仍然每本书单独记住） |
| Q7 | 已经读到最后一页的书，再次打开时从第一页开始 |
| Q8 | 条漫自动滚动中，手动滚动优先，松手后按原速度继续 |
| Q9 | 翻页过渡：可选淡入淡出，默认关闭 |
| Q10 | 双页模式“首页单独显示”默认关；“只移动一页”用 `Shift+←/→` |
| Q11 | `LICENSE` 版权人：**zhichangyao**。2026-11-29 修改：许可从 MIT 改为 **PolyForm Noncommercial 1.0.0**（允许非商业使用，不允许商业使用）；`packages/imageio_decoder` 插件仍是 MIT |
| Q12 | 文件夹里没有图片、只有子文件夹或子压缩包时，自动打开第一个；之后的“下一本”在这些卷之间切换 |
| Q13 | 条漫放大（2026-11-29 新增）：一个开关「铺满宽度」，打开后漫画宽度 = 窗口宽度（默认最宽 1000 逻辑像素）；W 键切换，状态全局记住；放大后滚动速度仍按屏幕上的 px/秒，不随宽度变化；切换时保持屏幕顶部显示的是同一行。打开铺满时同时进入全屏；关掉时，全屏如果是这个开关打开的就一起退出（用 F 进的全屏保持）；下次启动不会自动全屏 |
