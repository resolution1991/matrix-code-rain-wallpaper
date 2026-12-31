# Matrix code rain wallpaper

当前版本 / Current version **0.7.2**

## 中文

**Matrix code rain wallpaper** 是一款轻量级 macOS 菜单栏动态壁纸应用。它使用 Metal 在桌面层渲染代码雨和由字符点阵构成的数字时钟，并通过低帧率、字形图集、实例化绘制和按需更新控制 CPU、GPU 与内存占用。

### 主要功能

- Matrix 风格代码雨桌面动画。
- 由代码雨字符簇构成的数字时钟，可随时关闭。
- 雨滴密度可选择低、中（默认）、高，分别为基准密度的 80%、100%、120%。
- 数字时钟采用紧凑字符间距和经过调整的绿色亮度。
- 代码雨与时钟从大写英文字母、大写希腊字母、阿拉伯数字和基础片假名中取字。
- 支持开机自启动、全屏自动暂停和离电自动暂停。
- 所有设置通过 `UserDefaults` 自动保存。
- 菜单栏图标以断续门框和三列点阵雨呼应 App 图标，由系统适配明暗和非活动屏淡化。

### 多屏同步与性能采样

「多屏同步雨景」默认开启。同一 GPU 上的屏幕共享雨景和时钟画面，各屏按整像素从中心取景，时钟按共同可见区域居中。可在菜单栏关闭同步，让各屏独立播放。应用会保存选择。仅有一块屏幕的 GPU 直接绘制画面。

开启「全屏自动暂停」后，不透明窗口铺满某块屏幕从菜单栏或刘海下缘到屏幕底部的整块区域时，该屏壁纸自动停绘。普通最大化窗口、并排铺满的窗口和原生全屏均可触发。露出这块区域后，该屏会跟上当前的同步雨景。

可在菜单栏选择「性能采样 → 开始 30 秒采样」，结束后选择「复制最近报告」。报告列出每屏的播放时长、暂停原因和时长，并以该屏播放时段计算帧率及帧间隔 P95。报告也包含 GPU 命令耗时、绘制次数、进程内存占用和本次启动以来的内存峰值。比较独立和同步播放时，让两个桌面都可见，使用相同的屏幕、密度、时钟和供电设置。

### 复古点阵

复古点阵使用内置的美咲 Gothic 第 2 字模，覆盖 46 个基础片假名、24 个希腊大写字母、26 个英文大写字母和 10 个阿拉伯数字。[片假名与希腊字母对照](Documentation/pixel-kana-greek.png)

每块屏幕使用短边约 720 像素或更小的画布，以整数倍率显示。macOS 以高于面板分辨率的尺寸合成桌面时，应用按面板的像素网格对齐每个点阵像素。例如原生 4K 屏以 1280×720 绘制，1080p 屏以 960×540 绘制。雨列按下落速度使用 5×5、6×6 或 7×7 的原生点阵，快列的字更大、更亮。同列相邻字格留出 2 个画布像素。时钟的每个亮起单元由 3×3 个字符组成，前景字按原生字号或整倍尺寸绘制，常用画布尺寸带有淡绿色光晕。窄画布优先使用较小的原生字模。

### 0.7.2 更新

- 普通窗口铺满一块屏幕顶栏下方的区域时，该屏壁纸自动停绘，露出后恢复。

### 0.7.1 更新

- 修复带刘海内屏进入原生全屏时的自动暂停。系统为摄像头留出的区域纳入逐屏判断。

### 0.7.0 更新

- 使用复古点阵渲染，按面板像素对齐笔画。雨字按下落速度选用三档尺寸，时钟的每个亮起单元由 3×3 个字符组成。
- 默认开启多屏同步。同一 GPU 上的多个屏幕复用整帧雨景，各屏可根据遮挡状态分别暂停和恢复。
- 更新菜单栏矢量图标，由 macOS 处理明暗适配和非活动屏淡化。
- 30 秒采样报告按各屏的实际播放时长计算帧率，并记录暂停原因和时长。

### 0.5.1 更新

- 共享同一 Metal 设备上的字形图集和 UV 缓冲，减少多屏窗口的重复初始化。
- 显示器休眠时暂停周期性全屏/电源检查，唤醒后自动恢复。
- 将全屏检测移出主线程，并修复主屏上方、左侧副屏的坐标换算。
- 增加全屏覆盖几何测试和统一的 macOS 启动/验证入口。

### 0.5.0 更新

- 增加数字时钟显示开关。
- 增加低、中、高三档雨滴密度。
- 关闭时钟后释放相关纹理、缓冲和字符状态，并停止时钟更新与绘制。
- 收紧数字时钟字符簇内及字符簇间距，调整字符亮度。
- 更换正式应用图标。
- 修复并稳定应用打包及 ICNS 生成流程。

### 构建

要求：macOS 13 或更高版本、Xcode Command Line Tools、Swift Package Manager。

```sh
Scripts/build-app.sh
```

应用包生成位置：

```text
dist/Matrix code rain wallpaper.app
```

在项目根目录运行 `Scripts/test.sh` 可执行回归测试。

## English

**Matrix code rain wallpaper** is a lightweight macOS menu-bar wallpaper app. It uses Metal to render animated code rain and a character-mosaic digital clock on the desktop layer while keeping CPU, GPU, and memory usage low through a reduced frame rate, a reusable glyph atlas, instanced drawing, and event-driven updates.

### Features

- Matrix-style animated code rain rendered as a desktop wallpaper.
- Character-mosaic digital clock that can be turned off.
- Low, medium (default), and high rain density at 80%, 100%, and 120% of the baseline density.
- Compact clock-character spacing with tuned green brightness.
- Rain and clock glyphs use uppercase Latin and Greek letters, digits, and basic katakana.
- Launch at login, pause in full screen, and pause on battery controls.
- Persistent settings through `UserDefaults`.
- The menu bar icon echoes the app icon's doorway and pixel rain, with native tinting and dimming.

### Shared scenes and performance sampling

**Sync Rain Across Displays** is on by default. Displays on the same GPU use centered, whole-pixel crops of a shared rain and clock frame. The clock fits the common visible area. Turn off sync in the menu bar for independent playback. The app remembers the choice. A GPU with one display draws directly to it.

With **Pause in Full Screen** enabled, a display pauses when opaque windows cover its full width from below the menu bar or camera housing to the bottom edge. Maximized, tiled, and native fullscreen windows can trigger this. Once part of the area is exposed, the display rejoins the synchronized scene.

Select **Performance → Start 30s Sample**, then **Copy Last Report**. The report lists playback time and pause durations by reason for each display, with presented FPS and P95 frame intervals measured during playback. It also includes Metal workload counts and timings, sampled process footprint and its peak since launch. To compare synchronized and independent playback, keep both desktops visible with the same density, clock and power settings.

### Retro pixels

The built-in 8×8 Misaki Gothic No. 2 font covers all 46 katakana and 24 uppercase Greek letters in the repertoire. [Glyph reference sheet](Documentation/pixel-kana-greek.png)

Each display uses an integer-scaled canvas with a short edge of about 720 pixels or less. When macOS renders the desktop above the panel's native resolution, the app aligns the canvas dots to the panel grid. A native 4K mode uses a 1280×720 canvas and a 1080p mode uses 960×540. Rain columns draw native 5×5, 6×6, or 7×7 bitmaps, with larger and brighter glyphs in faster columns and a two-pixel gap between glyphs. Each lit clock cell contains a 3×3 character cluster. The clock draws its foreground at native size or an integer multiple, with a faint green glow at typical canvas sizes. Narrow canvases use compact bitmaps where they fit.

### What's New in 0.7.2

- Wallpaper pauses independently on each display when windows fill the area below the menu bar, and resumes when part of that area is exposed.

### What's New in 0.7.1

- Fullscreen pause now accounts for the camera housing on built-in displays.

### What's New in 0.7.0

- Retro pixel rendering aligns glyph strokes to each panel's pixel grid. Rain glyphs use three sizes based on falling speed, and the clock uses 3×3 character clusters.
- Display synchronization is on by default. Displays on the same GPU can reuse a scene and pause independently when fully covered.
- The vector menu bar icon uses native appearance and inactive-display dimming.
- The 30-second sample reports FPS over active playback and records pause reasons and durations by display.

### What's New in 0.5.1

- Shared the Metal glyph atlas and UV buffer per device to avoid repeated initialization across wallpaper windows.
- Suspended periodic fullscreen and power checks while displays sleep, then re-armed them on wake.
- Moved fullscreen detection off the main thread and fixed coordinate conversion for displays above or left of the primary display.
- Added fullscreen-coverage geometry tests and a reproducible macOS launch/verification entrypoint.

### What's New in 0.5.0

- Added a digital-clock visibility toggle.
- Added low, medium, and high rain-density settings.
- Clock textures, buffers, and glyph state are released when the clock is disabled; clock updates and drawing are also skipped.
- Tightened spacing within and between clock character clusters and tuned character brightness.
- Replaced the official application icon.
- Stabilized application packaging and ICNS generation.

### Build

Requirements: macOS 13 or later, Xcode Command Line Tools, and Swift Package Manager.

```sh
Scripts/build-app.sh
```

The packaged application is generated at:

```text
dist/Matrix code rain wallpaper.app
```

### Run tests

```sh
Scripts/test.sh
```

`Scripts/test.sh` runs the Swift Testing suite. It works out of the box under a
full Xcode toolchain, and transparently adds the Swift Testing framework paths
when building with the standalone Command Line Tools.

## Project Structure

```text
Assets/                         Application icon source assets
Packaging/                      macOS application bundle metadata
Scripts/                        Build and icon generation scripts
Sources/MatrixCodeRainWallpaper AppKit, Metal rendering, settings, and services
```

Local build output, packaged applications, performance samples, and rollback snapshots are excluded from version control.

## Author

Designed, iterated, optimized, and packaged by **Algernon** with assistance from **Codex**, OpenAI's coding agent.

## 许可证

本项目中由维护者享有版权的原创内容采用 [MIT + NO CLAUDE（MITNC-1.0）](LICENSE) 许可。维护者不授权 Anthropic 及协议第 2 条定义的其他排除方抓取、训练或以其他方式使用这些内容。第三方代码、字体、数据及其他材料沿用各自的许可。

Original material owned by the maintainer is licensed under [MITNC-1.0](LICENSE), which excludes Anthropic and other parties defined in Section 2. Third-party materials retain their own licenses, including the [Misaki font](Packaging/Misaki-Font-License.txt).
