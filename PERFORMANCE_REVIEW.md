# Performance Review — Matrix Code Rain Wallpaper

> 目标：在不降低任何视觉效果、不阉割既有功能的前提下，是否还有降低系统资源占用（CPU / GPU / 内存 / 功耗）的空间。

结论先行：**这已经是一个优化得相当好的版本**（低帧率 16 FPS、字形图集、实例化绘制、CPU→GPU 缓冲版本化避免重复上传、三缓冲、事件驱动的时钟、时钟关闭即释放资源）。在经过 `swift build -c debug --disable-sandbox` 验证编译干净、并阅读全部源码与已提交的性能采样后，剩余空间是**有限但真实**的，主要落在「空闲/休眠时段的无效唤醒」和「多屏下的重复资源」上，而非主渲染热路径。

---

## 1. 当前资源画像（依据代码 + 已提交采样）

**CPU**
- 每帧 `draw(in:)` 内 `updateState` 遍历列（示例：2560×1440 下 high 密度约 170 列），并把 `headY` 拷入共享缓冲；顶格自耗函数集中在 `draw(in:) → prepareRainHeadYBuffer / updateState`（见 `performance-sample-16fps-rendering.txt` 等）。绝对量级为个位数 % 的单个核心。
- Swift 堆分配已基本被排除在热路径之外（无热循环内 alloc，缓冲复用、仿射变换为栈值）。

**GPU**
- 主导成本是「可见时的全屏 16 FPS 合成 + 混合」，这是效果本身的固有开销。
- 时钟在「脏即重渲」的离屏纹理里做二次渲染，再单次 blit，设计高效。

**内存**
- 缓冲有界且复用：rain 列静态缓冲 ×3、字形索引 ×3、headY ×3；字形图集 512×512 rgba8（约 1 MB）；时钟离屏纹理随布局而定，关闭时钟即释放。

**明确的乐观结论**：可见的持续动画下，16 FPS 的全屏合成不是靠裁剪特效可以省掉的；真正的可省项在「非可见时段」和「重复构造」上。

---

## 2. 优化机会（按价值与安全性排序，均不改变效果）

### P1（中价值 · 零效果变化）· 显示器休眠 / 锁屏时挂起周期性定时器
现状：`WallpaperController` 在开启「全屏自动暂停」后常驻 8s 的 `fullscreenCheckTimer`（每次调 `CGWindowListCopyWindowInfo`）和 60s 的 `powerCheckTimer`（每次 IOKit 查电量）。二者在**显示器休眠、机器合盖待机、仅外接屏工作等非可见时段仍持续触发**，产生不必要的套接字节/电源唤醒。
建议：监 `NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification`（以及可选的 `sessionDidResignActive/Activate`）；休眠时置 `isPaused=true` 并 `invalidate` 周期性定时器，唤醒时恢复并 `resetFrameClock()`。
收益：把空闲态 CPU 唤醒基本降到 0，零效果影响，改动小、风险低。

### P2（中价值 · 零效果变化）· 全屏覆盖度扫描移出主线程
现状：`WallpaperController.updateFullscreenPauseState` 在主运行循环里执行 `CGWindowListCopyWindowInfo` + 对「每个屏幕 × 每个窗口」做矩形覆盖判断（`FullscreenCoverageMonitor.covers`）。它由 8s 定时器与一整套 `NSWorkspace` 应用激活/隐藏/启动/退出通知（已 0.25s 防抖）触发；窗口多时会在主线程造成瞬时阻塞（可能影响菜单栏点击等 UI 响应）。
建议：仿照已有的电量检测模式，用一个「in-flight 合并」标志把扫描丢到 `DispatchQueue.global(qos: .utility)`，结果回主线程 `applyPauseState()`。设置开关判断保留原样。
额外说明：`FullscreenCoverageMonitor` 的坐标换算重构（未提交改动）逻辑正确且有测试覆盖，无需改动，仅需把整体扫描移出主线程。

### P3（小价值 · 零效果变化）· 跨屏共用字形图集
现状：每个 `NSScreen` 创建一个 `WallpaperWindow` → 各自新建一个 `MetalRainRenderer`，每次都在窗口创建时用 CoreGraphics 重新光栅化 114 个字形的图集（512×512 rgba8 ≈ 1 MB）并重建 `glyphUVs` 与 `glyphUVBuffer`。多显示器下启动时间与内存成倍重复。
建议：把 `makeGlyphAtlas` / `makeGlyphUVs` / `glyphUVBuffer` 提升为进程级一次性构建的静态缓存，各 renderer 只持引用（glyphUVBuffer 恒不改动，可安全共享）。
收益：多屏启动更快、内存更少；单屏无感。风险低。

### P4（低价值 · 可选）· 去掉 `draw(in:)` 每帧冗余的 `resize(to:)`
MTKView 的大小变化已由 `drawableSizeWillChange` / `setFrameSize` / `viewDidMoveToWindow` 统一驱动；`draw(in:)` 内每帧再调 `resize(to:)` 稳态下被 guard 挡掉，成本仅是两次浮点比较。可不动（只在改该文件时顺手删）。

### P5（低价值 · 建议不做）· 缩短短列的实例槽位
雨点 pass 每帧必然 dispatch `columns × 34` 个实例，短列（length 10–32）超出其可见长度的槽位产出的三角形被 shader 用 `visibleMask` 归零成「退化三角形」，在光栅化前被剔除——**没有 fragment 开销，只多付顶点着色器调用**。因 `rainVisibleSlotsPerColumn` 是共享 uniform，想真正省掉需要按列长分桶，复杂度高而收益极低（16 FPS 下 GPU 受 fill 而非 vertex 限制）。建议不做。

---

## 3. 建议的优化动作（若采纳）

按性价比推荐实施 **P1 + P2**（空闲/休眠零唤醒、主线程不卡顿），**P3** 作为多屏用户的顺手项；P4/P5 保持现状。每项改动前后各采一组 1 ms 采样（与仓库中 `performance-sample-*.txt` 同方法），确认 CPU/GPU 无回归。

### 实施状态（已完成）

| 项 | 状态 | 提交/改动位置 |
|---|---|---|
| P1 | ✅ 已实现 | `WallpaperController.swift`：新增 `configureDisplaySleepMonitoring()`，监 `screensDidSleep/Wake`；休眠时置 `isPausedForDisplaySleep`、`suspendPeriodicTimers()` 挂起全屏+电量定时器并暂停渲染；唤醒时 `rearmPeriodicTimers()`、重查全屏/电量并恢复。`isEffectivelyPaused` 已并入此状态。 |
| P2 | ✅ 已实现 | `WallpaperController.updateFullscreenPauseState()`：仿电量检测的 `fullscreenCheckInFlight` 合并标志，把 `CGWindowListCopyWindowInfo` + 覆盖扫描移到 `DispatchQueue.global(qos: .utility)`，结果回主线程 `applyPauseState()`。 |
| P3 | ✅ 已实现 | `MetalRainRenderer.swift`：`glyphSymbols/atlasCellSize/atlasColumns` 提升为 `static`，新增 `GlyphAtlas` 进程级缓存（按 `ObjectIdentifier(device)` 缓存，`NSLock` 保护），图集/UV/UV 缓冲改为进程内仅构建一次，各屏 renderer 共享。 |
| P4/P5 | ➖ 未做（建议保持现状） | 按文档第 2 节理由放弃。 |

---

## 4. 验证说明

- `swift build -c debug --disable-sandbox` 编译通过（含 P1–P3 改动，全绿）。
- `swift test --disable-sandbox` 全部 **8/8 通过**（`FullscreenCoverageMonitorGeometryTests`）。
- 交互式运行、GPU 采样与多显示器实测在本审查环境（文件沙箱禁 `sandbox-exec`、`/bin/ps` 等）未能执行；P1–P3 行为已在代码层验证编译与测试正确，真机效果建议按第 3 节各采一组 1 ms 采样复核。