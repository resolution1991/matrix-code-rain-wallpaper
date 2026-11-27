# Performance Review — Matrix Code Rain Wallpaper

各节记录对应开发版本的测量结果。0.7.0 的播放模式和采样入口见 [README](README.md)。

## 0.6.6 · 雨字绘制、逐屏停绘与同步输出

雨字矩形由 6 个顶点改为 4 个，实例数、字形图集、坐标和混色规则沿用 0.6.5。同一 GPU 上两块规格匹配的高分辨率 Retina 屏开启经典样式与多屏同步时，共用一次雨景状态更新和一张时钟纹理，再分别绘制。直绘适用于 2× 或更高缩放、每屏绘制面积至少为 2560×1440 像素的组合。复古点阵、低分辨率、1× 缩放及混合尺寸继续共用整帧纹理。

M5 离屏 A/B 使用 0.6.5 的 106 字字表、固定随机种子、固定时钟序列和相同画布。每轮预热 160 帧，再测 480 帧，交替运行 5 轮。表中为各轮平均 GPU 耗时的中位数。单屏行比较 6 顶点和 4 顶点。双屏行使用同一个 4 顶点着色器，对照渲染一次并输出两次、共享状态后分别直绘两种路径。125 轮抽取的 625 张输出均与对应的基准像素一致，双屏每次还比较了两个输出。

| 画布与模式 | GPU 时间 / 帧或双屏同一帧 | 变化 |
|---|---:|---:|
| 855×554 复古点阵，单屏 | 0.044 → 0.039 ms | −13% |
| 1280×720 复古点阵，单屏 | 0.056 → 0.050 ms | −12% |
| 2560×1440、2× 经典样式，双屏中密度 | 0.360 → 0.246 ms | −32% |
| 3840×2160、2× 经典样式，双屏中密度 | 0.756 → 0.570 ms | −25% |
| 3840×2160、2× 经典样式，双屏高密度 | 0.770 → 0.592 ms | −23% |

1× 的双 1080p 和双 1440p 上，直绘的 GPU 时间分别增加约 4% 和 14%。双 4K 1× 的收益随密度变化，高密度下中位数收益约 4%，帧耗时 P95 上升。符合直绘条件的双 4K 避免分配一张约 31.6 MiB 的 BGRA8 中间纹理，这是原始容量估算。离屏 GPU 时间统计为应用各命令缓冲耗时之和。桌面合成与长期进程内存需实机采样验证。

开启全屏自动暂停时，逐屏停绘要求全屏候选窗口覆盖整块显示器、窗口整体 alpha 为 1、AppKit 同时报出壁纸窗口不可见。可见屏保留原有同步布局，恢复的屏跟上当前帧。34 项 Swift 测试通过，覆盖遮挡几何、路由选择、同步像素及两路输出接续。物理双屏上的遮挡、插拔和睡眠恢复仍待实测。

M5 只连接内屏，使用 855×554 复古画布。对 0.6.5 与最终 0.6.6 App 分别录制约 15 秒 Metal System Trace，两版均实际呈现 15.00 FPS，帧间隔 P95 均约 66.9 ms。应用 GPU 活跃区间去重后为 2.318 → 1.966 ms/s。0.6.5 已运行约 54 分钟，进程内存峰值 63.0 MiB。新版本启动后的采样内存峰值为 63.0 MiB，采样结束时为 62.8 MiB。历史约 700 MB 的峰值仍待在原使用条件下追踪。

## 0.6.4 本地预览 · 雨列纵向字距

复古雨字的字格间距为 2 个画布像素，字号 5×5、6×6、7×7 对应的行高分别为 7、8、9。拖尾按物理画布距离计算，绘制实例数按新行高和场景高度取上限。M5 上 30 项测试通过，覆盖各字号和缩放下的字距、拖尾及共享画面。

Apple M5 内屏使用 855 × 554 drawable，接电、中密度、独立雨景、时钟开启。临时 Release 副本在 30 秒内呈现 450 帧，15.00 FPS，帧间隔 P95 为 66.7 ms。应用 GPU 命令耗时累计 1.81 ms/s，采样内存峰值 63.1 MiB。窗口画面可见紧凑字距、亮头及拖尾。

## 0.6.3 本地预览 · 原生雨字点阵

0.6.2 以最近邻将雨字的 8×8 字模绘成不同宽高，某些目的尺寸会重复同一行源像素。例如 `E` 绘成 12 像素高时，三条横画依次占 1、2、1 像素。0.6.3 让雨字分别使用 5×5、6×6、7×7 的原生字模，按整像素定位并一对一采样。M5 上 29 项测试通过，包含全部尺寸字库的采样、常见横画和时钟回归。

Apple M5 内屏接电，以临时 Release 副本在中密度、独立雨景和时钟开启的配置下复测。855 × 554 drawable 在 30 秒内呈现 450 帧，15.00 FPS，帧间隔 P95 为 66.7 ms。应用 GPU 命令耗时累计 1.66 ms/s，采样内存峰值 63.2 MiB。以上为一次短采样。

## 0.6.2 本地预览 · 点阵视觉修复

同一 Apple M5 内屏接电，在 855 × 554 的实际 drawable 上使用独立雨景、中密度和数字时钟。以临时 Release 副本调用内置采样，预热 8 秒后采 30 秒。呈现 450 帧，15.00 FPS，帧间隔 P95 为 83.3 ms，应用 GPU 命令耗时 1.32 ms/s，采样内存峰值 62.9 MiB。0.6.1 相同配置的一次采样为 15.00 FPS、1.37 ms/s、62.8 MiB。雨景随机变化，以上为两次短采样。窗口画面可见雨列字号与亮度分层，以及含九个字符的时钟笔画。双屏真实负载和 700 MB 峰值仍待实测。

## 0.6.1 本地预览 · 共享整帧与实机采样

「多屏同步雨景」可以独立于字体样式开关，默认关闭。同一 Metal 设备上的多个窗口共用一个模拟器和一张已绘制的雨景，时钟也在这张图上合成一次。任何有可用输出的窗口都能推进场景。每秒划分为 16 个动画时刻，同一时刻只提交一次场景绘制。每屏按自身节奏取最新已提交的帧。GPU 忙时跳过暂时不能处理的工作。只有一个输出的 GPU 直接绘制。共享纹理无法分配时，各屏回退到独立绘制。

共享源采用中心裁切。复古模式保持每个内部像素与源纹素一一对应，经典模式的源纹理面积限制在最大单屏实际绘制像素数内。不同缩放或横竖混用时，经典模式在部分屏幕上可能略柔和。时钟依据所有输出共同可见的宽高生成。同尺寸或其他 1:1 裁切使用 GPU 纹理复制，需缩放时按屏幕采样共享画面。所有读写在同一命令队列按序提交，共享纹理显式启用 Metal 的依赖跟踪。[Metal 资源依赖](https://developer.apple.com/documentation/metal/mtlhazardtrackingmode/tracked) · [MetalKit 显示缓冲](https://developer.apple.com/documentation/metalkit/mtkview/framebufferonly)

| 同一 GPU 上的组合 | 共享源尺寸 | 额外一张共享源的原始大小 |
|---|---:|---:|
| 双 4K 横屏，复古 | 1280 × 720 | 3.52 MiB |
| 4K 横屏与 4K 竖屏，复古 | 1280 × 1280 | 6.25 MiB |
| 双 4K 横屏，经典，同一缩放 | 3840 × 2160 | 31.64 MiB |

在双 4K 横屏的复古模式，假设每屏实际分配三张 BGRA8 显示缓冲，加上单张共享源，两类纹理的原始像素合计约 **24.61 MiB**。独立模式的六张显示缓冲约 **21.09 MiB**。时钟、驱动对齐、颜色合成和 WindowServer 的开销另计。独立和同步两种模式应在相同的低分辨率上比较。

CPU 侧对实际帧调度代码回放了 30 秒的双屏请求，每屏 480 次，两屏合计 960 次，对应 480 次场景生成决策。测试也覆盖横竖屏的整数像素裁切、不同缩放的纹理预算、移除显示器和设置迁移。

**采集同机数据。** 在两个可见桌面上固定样式、时钟和密度，先关闭同步，在菜单「性能采样」开始 30 秒采样并复制报告。再只打开同步，以相同方式采一份报告。「共享雨景绘制」是源场景提交次数，「共享帧输出」是各屏复制或采样的提交次数。各命令缓冲的 GPU 时间取完成回调的时间戳，按采样秒数归一化。多个命令或设备的工作可以重叠。帧率来自每个 drawable 的实际显示回调。内存每秒读取本进程的 physical footprint，另读本次启动以来的峰值，方便核对短时或较早发生的 700 MB 高水位。[GPU 时间戳](https://developer.apple.com/documentation/metal/mtlcommandbuffer/gpuendtime) · [呈现时间](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime)

0.6.1（build 8）的 Apple Silicon Release 包通过解压后的签名与文件校验。M5 实机上 26 项测试全部通过，包括实际 drawable 切换、共享帧像素与移除一路测试输出，以及经典样式的线性采样。内存采集也通过了短时分配测试。两次轮询之间写入并释放 32 MiB，轮询均读到 1.7 MiB，内核保留的进程峰值为 33.7 MiB。

### 2026-11-21 · Apple M5 单内屏实测

内建视网膜屏的逻辑尺寸为 1710 × 1107 pt，backing scale 为 2×，接电，中等雨滴密度，时钟开启。用同一份 0.6.1 源码构建临时 Release 验收副本，自动启动内置采样并写出报告。首轮报告显示暂停，有效采样均通过启动参数关闭验收副本的全屏和离电自动暂停。每组启动新的进程，预热 8 秒后采 30 秒。

| 雨景模式 | Metal drawable | 实际呈现 | 帧间隔 P95 | 应用 GPU 耗时 | 采样内存峰值 |
|---|---:|---:|---:|---:|---:|
| 经典，独立 | 3420 × 2214 | 15.00 FPS | 83.3 ms | 10.44 ms/s | 132.2 MiB |
| 复古点阵，独立 | 855 × 554 | 15.00 FPS | 83.3 ms | 1.37 ms/s | 62.8 MiB |
| 复古点阵，同步开启 | 855 × 554 | 14.97 FPS | 83.3 ms | 1.37 ms/s | 62.6 MiB |

与经典独立模式相比，点阵独立模式的应用 GPU 命令耗时低约 87%，采样内存峰值低约 52%。窗口画面中可见点阵片假名、希腊字母和数字时钟。单屏开启同步时提交 450 次直绘，共享雨景绘制和共享帧输出均为 0。

原运行副本的二进制与交付包逐字节一致，运行 50 分 42 秒后测得进程占用约 89.6 MiB，启动以来的峰值约 139.8 MiB。采样结束后已重新打开原副本。双屏共享收益、物理热插拔、休眠恢复与约 700 MB 的高水位仍待按实际使用条件验证。

## 0.6.0 本地预览 · 复古点阵与多屏

菜单中的「复古点阵」启用内置美咲 Gothic 第 2 字模。已按实际上传的纹素与生产 UV 逐格核对全部 114 个字符。46 个片假名和 24 个希腊大写字母各自在本组内字形唯一。两组易混片假名的点位差分别为 15（シ／ツ）和 13（ソ／ン）。雨滴、时钟都以 1:1 采样完整 8×8 字模，窄屏时钟可将每个笔画单元从 3×3 个字符排至 2×2 或 1×1。[字形对照](Documentation/pixel-kana-greek.png)

应用直接缩小每块屏幕的 Metal drawable，时钟纹理也以内部画布像素绘制。两块 3840×2160 的屏幕会各自选择 1280×720。按每屏三张 BGRA8 颜色缓冲估算，双屏原始像素从 189.84 MiB 变为 21.09 MiB。系统实际分配量与整机 GPU 耗时需要在活动双屏上测量。当前实现为每屏独立雨景，共享同一 GPU 上的字形图集、UV 缓冲、着色器库和对应样式的管线。时钟字符、亮度和变换时间也跨屏共用，一次变换只生成一份快照，各屏按尺寸绘制。各窗口在 GPU 完成一帧后才复用对应的雨滴和时钟顶点缓冲。显示器热插拔按 ID 增减窗口。

0.6.0（build 7）的 Apple Silicon 应用包通过解压后的签名校验。16 项回归测试中 15 项通过，依赖真实 Metal 设备的视图切换测试在当前环境跳过。实际双屏 GPU 时间、长时间内存峰值与桌面缩放后的观感还需在活动显示器上验证。

下文保留 0.5.1 的基线测量与备选方案，其中的源码行号对应发布提交 `2fab4cb`。

## 0.5.1 专项复核 · 2026-11-21

用户在实际使用中观察到 GPU 偶尔占满一颗核心、内存曾达到约 700 MB。多块扩展屏必须能够同时播放动画。针对持续显示时的 GPU 开销，先试字形裁边，并按下文的多屏方案比较逐屏绘制和跨屏共享。内存测试优先跟踪每块屏幕的全尺寸显示缓冲，以及显示器配置变化后旧窗口和渲染器的释放。

本次检查对应 `main@5f0b494`，其运行代码与发布提交 `2fab4cb` 一致。本机已安装的 0.5.1（build 6）可执行文件与项目打包产物逐字节一致。读取到的用户设置是中密度、时钟开启、全屏和离电自动暂停均开启。峰值发生时的屏幕配置、供电状态和监控工具口径仍未知。

### 1. 持续显示时，GPU 在画什么

**字形周围的透明像素。** 当前雨滴将一个 `64 × 64` 图集格子内缩至 `61 × 61` 后，映射到整个字符矩形。像素着色器对矩形做双线性采样，再用覆盖度混合颜色。因此笔画周围完全透明的部分同样进入光栅化范围。[字形 UV](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L1330) · [着色器](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L298)

我用当前的 AppKit 光栅化代码在本机重建了 114 个字形。按着色器使用的通道找出非零像素的外接矩形，每边再保留 2 个纹素用于过滤。114 个字形等权平均，新矩形的面积是原来的 **27.8%**。用 4 组输出尺寸和 3 种亚像素偏移进行 CPU 双线性采样，落在拟裁去区域的 1,259,827 个样本中，非透明样本为 0。这项试验衡量的是字形矩形覆盖面积，整帧还包括全屏画面输出、时钟合成和显示系统的工作。

建议先只改雨滴。图集生成时保存每个字形的 UV 边界、相对原中心的偏移和尺寸比例，让顶点与 UV 同步收紧，保持原有笔画位置、粗细、亮度和运动。固定随机种子、时间及分辨率，逐像素比对图片，同时比较 GPU 毫秒/帧。这样能单独测出这项优化的价值。

**雨列的无效顶点。** 雨列实际长度为 10–32 格，提交时每列固定预留 34 个实例，每个实例 6 个顶点。可见性检查在源码中的索引和 UV 读取之后，超出范围的实例在顶点阶段折叠成零面积三角形。下表用当前雨列生成、回收和更新代码在 CPU 上重放，以种子 42、中密度、关闭时钟、固定 16 次更新/秒，预热 60 秒后统计 300 秒。[雨列与槽位](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L646) · [绘制调用](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L595)

| 示例逻辑尺寸（点） | 雨列数 | 每帧提交实例数 | 在顶点阶段折叠的实例 |
|---|---:|---:|---:|
| 1440 × 932 | 80 | 2,720 | 58.3% |
| 1920 × 1080 | 106 | 3,604 | 56.5% |
| 2560 × 1440 | 142 | 4,828 | 53.0% |

可先保持一次实例化绘制，把矩形换成四顶点 `triangleStrip`，并对无效槽在读取字形和计算颜色前直接输出退化顶点。前者让提交的顶点数降至原来的三分之二。后者是否值得保留，可看 GPU 顶点阶段计数和耗时。已经折叠的槽位不会覆盖像素，两项试验的百分比不能与字形裁边相加。

**时钟的更新与合成。** 数字时间按分钟更新，组成数字的小字符各自每 2–8 秒变换，常规变动按至少 0.25 秒的间隔合批。任一字符变化都会重建全部点亮字符的前景和光晕，并清空重绘整张离屏纹理。其余帧仍把整块时钟矩形采样、混合到雨景上。16:9 屏幕上这个矩形约占画面面积的 13.7%。先用时钟开关及普通帧、时钟更新帧的 GPU 时间做对照，再决定是否值得局部更新或调整变换频率。[变换调度](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L629) · [离屏重绘](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L920) · [主画面合成](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L604)

### 2. 700 MB 应该从哪里查

每块屏幕单独持有窗口和 `MTKView`。视图使用 `BGRA8`，雨滴布局按逻辑点计算，主画面的 `drawableSize` 默认随视图的原生像素尺寸。Core Animation 的显示缓冲池默认上限为 3 张。下表按每像素 4 字节估算原始颜色数据，假定时钟开启、主画面和时钟使用同一像素比例。第一列是实际绘制像素的示例，使用缩放显示时应直接读取 `drawableSize`。[视图设置](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainView.swift#L12) · [Apple 对绘制尺寸的说明](https://developer.apple.com/documentation/metalkit/mtkview/drawablesize) · [显示缓冲数量](https://developer.apple.com/documentation/quartzcore/cametallayer/maximumdrawablecount)

| 每屏实际绘制像素示例 | 单张全屏颜色缓冲 | 若同时有 3 张 | 单张时钟纹理 |
|---|---:|---:|---:|
| 2880 × 1864 | 20.48 MiB | 61.44 MiB | 2.45 MiB |
| 3840 × 2160 | 31.64 MiB | 94.92 MiB | 4.34 MiB |
| 5120 × 2880 | 56.25 MiB | 168.75 MiB | 7.72 MiB |

这些数字能说明屏幕尺寸和屏幕数量带来的量级差异。实际分配数量、对齐、压缩、框架与驱动开销、共享表面的内存记账都要靠采集确定。在单块 4K 屏的示例下，3 张颜色缓冲加时钟约 99 MiB，与用户报告的峰值仍有很大差距。跨屏共用的字形图集实际是 `1024 × 512 × 4`，原始数据 **2 MiB**。同一 4K 示例若逻辑尺寸为 1920 × 1080、中密度，雨滴索引表只有 7,844 个 32 位整数，每份约 31 KiB。这些按屏幕尺寸有界的小缓冲优先级较低。[图集构造](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L1353) · [时钟纹理分配](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L984)

| 场景 | 当前实现与可改位置 | 如何判断是否值得改 |
|---|---|---|
| 外接屏插拔、分辨率或显示布局改变 | 每次屏幕参数通知都关闭全部窗口并重建。每个新渲染器都会从源码创建着色器库和三个管线状态，连配置未变的屏幕也要重建。按显示器 ID 对比新旧配置，复用原窗口和渲染器。同一 Metal 设备和像素格式共享不可变管线。 | 记录创建、销毁的窗口和渲染器以及同时存活的显示缓冲。若重配后内存阶梯上升且旧资源持续存活，这条路径应优先修。短时的新旧资源交叠与长期滞留需要分别观察。[窗口重建](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Desktop/WallpaperController.swift#L97) · [通知入口](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Desktop/WallpaperController.swift#L325) · [管线创建](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L445) |
| 双屏中仅一屏被遮住 | 全屏检测用 `allSatisfy` 汇总，控制器对所有窗口统一暂停或恢复。可在保留现有全局开关的前提下，逐窗处理明确的完全遮挡，并验证桌面层、Spaces 和 Mission Control。现有 92% 几何阈值允许露出桌面。 | 比较遮挡前后每屏实际提交帧数。目标是已完全遮住的屏幕停画、露出的桌面继续动。若系统本身就抑制提交，以实测增益决定是否增加逻辑。[覆盖判定](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Services/FullscreenCoverageMonitor.swift#L17) · [暂停状态](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Desktop/WallpaperController.swift#L279) · [Apple 窗口遮挡状态](https://developer.apple.com/documentation/appkit/nswindow/occlusionstate-swift.property) |
| 离电隐藏、长时间息屏 | 暂停目前设置 `isPaused`，离电另将窗口移出屏幕，渲染器仍持有离屏纹理等资源。可仅在长期不可见或内存压力时释放可重建资源，恢复时延迟创建。手动暂停时保留最后一帧。 | 观察休眠前、长时间隐藏后和唤醒后的存活纹理与首次显示延迟。当前视图未配置深度或多重采样附件，`releaseDrawables()` 的文档只涉及这两类附件。需要检查主颜色缓冲的实际生命周期。[视图暂停](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainView.swift#L39) · [Apple 对释放范围的说明](https://developer.apple.com/documentation/metalkit/mtkview/releasedrawables()) |
| 单屏稳定运行仍占用偏高 | 独立试验将显示缓冲上限由 3 设为 2。如果跟踪确认第三张平时已分配，在 4K 示例中相差一张约 31.6 MiB 的原始缓冲。更晚获取 drawable 可以缩短持有时间。 | 同时测实际分配数、等待 drawable 的时间及帧间隔 P95。雨滴的三份数据缓冲与系统显示缓冲是两套资源。收紧在途帧数时，用命令完成信号保护复用，特别注意当前单份、可被 CPU 重写的时钟实例缓冲。[获取 drawable](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L552) · [时钟实例上传](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L1107) · [Apple 最佳实践](https://developer.apple.com/library/archive/documentation/3DDrawing/Conceptual/MTLBestPracticesGuide/Drawables.html) |

若用户愿意用少量清晰度换取更低占用，可以另设渲染比例。宽高各调至当前的 75%，主画面的像素数与每张颜色缓冲的原始字节数会减少 **43.75%**。需要改变实际呈现用的 `drawableSize`，并同步检查时钟独立使用的 `backingScale`。用细小假名、时钟笔画和运动中的字符头部比较画质。帧率则单独测试，当前请求值为 16 FPS，实际呈现节奏由显示设备和系统决定。[时钟缩放](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L578) · [Apple 关于实际帧率的说明](https://developer.apple.com/documentation/metalkit/mtkview/preferredframespersecond)

### 3. 多块扩展屏同时播放

**副屏可以复用雨滴数据，也可以直接显示已经绘制好的雨景。** 两种方案省掉的工作不同。现有需求 FR-010 要求每屏独立随机序列，AC-007 验收每屏独立渲染和热插拔。以此为默认行为，同一场雨作为可选策略。同步只影响壁纸，用户仍可以在扩展桌面上放置不同的窗口。[需求规格第 10–11 节及 AC-007](Documentation/Matrix_Code_Rain_macOS_动态壁纸_需求规格说明书.docx)

0.5.1 已按 Metal 设备共享字形图集和 UV 缓冲。其余工作仍由各个 `MTKView` 的回调驱动。每屏分别创建管线和命令队列，推进自己的雨列、随机字符和时钟，最后提交自己的 drawable。代码依赖逻辑宽度计算雨列数量，依赖逻辑高度决定行数和雨尾回收时机，直接把主屏的列缓冲交给不同尺寸的副屏会改变画面布局。[已共享资源](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L53) · [逐屏更新与呈现](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L552) · [雨列尺寸](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L646)

| 方案 | 两块可见屏每个动画时刻的工作 | 画面和取舍 |
|---|---|---|
| 独立雨景，共享固定资源 | 两份雨列状态、两次雨景绘制。同一 GPU 和像素格式只需要一套渲染管线。按显示器 ID 复用窗口，插拔一屏只需增删对应实例。 | 保留各屏独立随机效果和原生清晰度。主要节省创建、重配开销。上一节的字形裁边还能逐屏降低持续绘制成本。 |
| 同步雨景，共享动画数据 | 一个场景时钟每帧推进一次雨头、字符变化和随机序列。兼容的窗口可读取同一份已完成的缓冲快照，两块屏幕各在自己的 drawable 上绘制。 | 适合内屏配不同尺寸、缩放或方向的外屏。以共同的逻辑坐标生成足够的列和行，按各屏视口取用，时钟各自居中。副屏省去模拟和重复上传，可以保持原生锐度，也无需新增全屏中间纹理。 |
| 同步雨景，共享已绘制画面 | 同组只生成一次雨景，绘入独立的可采样纹理。用现有 Metal 窗口时，两屏各用一次全屏绘制呈现它，副屏无需遍历和绘制字符。 | 先用于相同逻辑尺寸和绘制像素的屏幕。此时连时钟也能一次绘完。跨宽高比、像素密度或色彩配置时，优先复用状态并在各屏布局，避免拉伸、裁掉时钟或放大细字。 |

**共享帧由场景生成器提供。** 将生成器置于窗口之外，只要组内还有屏幕需要动画，就按目标帧率推进一次。主屏进入全屏、被移除或合盖后，剩余外屏应继续播放。同组 60 Hz 与 120 Hz 屏幕各自取最新可用帧，回调次数不叠加到动画速度。按设备、逻辑视口、实际像素、渲染格式和视觉设置决定能否复用同一张成图。只有一个输出的组沿用直绘。对已经提交给 GPU 的共享状态或纹理采用有界缓冲，等待所有读者完成后才复用该槽。慢屏跳过过期帧，避免拖住其他屏或积压内存。[Apple 多屏 GPU 选择](https://developer.apple.com/documentation/metal/getting-the-gpu-that-drives-a-views-display) · [Metal 设备内同步](https://developer.apple.com/documentation/metal/synchronizing-events-within-a-single-device)

当前 `framebufferOnly = true`，每个 drawable 的呈现目标也是它所属的图层。共享成图应使用带 `.renderTarget` 和 `.shaderRead` 的离屏纹理，保留各窗口现有的显示优化。若目标是让副屏连应用侧的全屏 Metal 绘制都省下，可另做对照原型：用 Metal 向 IOSurface 支撑的 `CVPixelBuffer` 绘制，将同一帧交给各窗口的 `AVSampleBufferDisplayLayer`。每块屏幕仍有系统合成、缩放或传输成本，能否节省整机功耗取决于实际显示路径。[当前视图设置](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainView.swift#L12) · [drawable 所属图层](https://developer.apple.com/documentation/quartzcore/cametaldrawable/layer) · [离屏渲染示例](https://developer.apple.com/documentation/metal/customizing-render-pass-setup) · [系统显示层](https://developer.apple.com/documentation/avfoundation/avsamplebufferdisplaylayer)

**双 4K 的成本预算。** 两屏均按 3840 × 2160 绘制时，假设各自分配了 3 张显示缓冲，其原始像素共约 **189.84 MiB**。共享离屏方案若另保留两张全尺寸生产纹理，会增加 **63.28 MiB**，上述两类合计约 **253.13 MiB**。驱动记账、压缩和实际分配数另测。沿用第 1 节的 1920 × 1080 逻辑点重放，雨滴矩形与屏幕相交的面积之和平均为整屏 **17.15%**，普通帧的时钟合成矩形约为 **13.7%**。相比之下，Metal 呈现共享成图时，每个窗口都要采样一整屏。这些是几何与容量估算，整帧清屏、写回及硬件缓存的成本都需要单独测量。雨景较稀疏时，共享状态并逐屏直绘值得优先试。

**验证进度。** 在 macOS 13 部署目标下，已编译系统显示层原型的提交接口，并验证两个 `CMSampleBuffer` 可引用同一个普通 CPU 像素缓冲。当前环境无活动显示器或 Metal 设备，创建 IOSurface 支撑的像素缓冲返回 `-6662`。上述原型尚未验证 GPU 成图分发、系统是否发生额外复制，以及双屏能耗。

### 4. 点阵字体与低分辨率画布

**建议把 8×8 点阵与约 720 行的内部画布作为复古模式的首选。** 绿色点阵和亮头拖尾适合表现早期终端的质感。清晰度取决于每个字符在内部画布分到的像素、放大倍率，以及时钟小字之间的留白。美咲 Gothic 第 2 是为这种尺寸设计的日文字体。本次使用的字库覆盖项目全部 114 个字符。[美咲字体与实物原型](https://littlelimit.net/misaki.htm) · [样图用的字模数据](https://github.com/Tamakichi/Arduino-misakiUTF16/blob/master/src/misakiUTF16FontData.h)

以 1920 × 1080 逻辑点、中密度的 106 列为例。当前列距是 18 点，雨滴字框宽度由字体大小和列距共同决定，为 11.55–15.84 点。下表让各档维持相同构图，内存为单张 BGRA8 颜色缓冲的原始大小。[布局及字框计算](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L1155)

| 内部画布 | 每列间距 | 雨滴字框宽 | 单张缓冲 | 适用效果 |
|---|---:|---:|---:|---|
| 1280 × 720 | 12 px | 7.7–10.6 px | 3.52 MiB | 可安排完整 8×8 字模，保留片假名、拉丁与希腊字母的区分 |
| 854 × 480 | 8 px | 5.1–7.0 px | 1.56 MiB | 部分细笔画消失。可减少列数或为远景选用专门的窄字模 |
| 426 × 240 | 4 px | 2.6–3.5 px | 0.39 MiB | 保持 106 列时接近抽象光点。若以 8 像素字、2 像素间距重新排版，可容纳 42 列完整大字 |

对照图取自同一帧，采用当前雨列几何、颜色与时钟布局。第一行重建系统字形图集，其余各行更换为美咲点阵。点阵在原字框内取正方形、对齐像素，以最近邻显示到同一 4K 尺寸。ASCII 尽量取字体的全角字形，保证与片假名同格。点阵原本较饱满，按旧时钟间距直接替换会让小字相连。单独的 720p 样帧把雨滴与时钟前景的小字固定为 8×8，保留笔画间空隙。两个图均为 CPU 静帧示意。[五档同帧局部对照](Documentation/pixel-rain-resolution-study.png) · [重新排版的 720p 完整样帧](Documentation/pixel-rain-720p.png)

测试这组字模的最近邻缩小时，`0` 和 `8` 在 3×3 下得到完全相同的图案，`+` 的笔画全部消失。用整数倍率放大可以忠实保留**已有**点阵。例如 1280 × 720 在 4K 屏正好放大 3 倍，在 2560 × 1440 屏放大 2 倍。1920 × 1080 屏可选 960 × 540 以获得 2 倍放大，但需要重新检查列数。不同宽高比、Retina 缩放和竖屏按各自的实际绘制尺寸选取画布，避开拉伸或粗细交替的像素排列。[整数缩放示例](https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html#integer-scaling)

**性能收益取决于降低哪一层的分辨率。** 0.5.1 已经只在创建图集时光栅化字体。每屏在 4K 改用 720p 实际 drawable 时，主颜色缓冲原始大小由 31.64 MiB 降为 3.52 MiB，像素数为原来的九分之一。若保留原生 4K drawable、仅在低清离屏纹理画雨，场景绘制可变轻，但 4K 显示缓冲仍需计入预算。时钟目前按窗口的 backing scale 单独分配，也要纳入渲染比例。当前字形采样使用线性过滤，复古模式应验证字模采样和最终放大两处的最近邻效果。[视图设置](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainView.swift#L12) · [现有采样器](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L322) · [时钟缩放](https://github.com/resolution1991/matrix-code-rain-wallpaper/blob/2fab4cb/Sources/MatrixCodeRainWallpaper/Rendering/MetalRainRenderer.swift#L578) · [MetalKit 的绘制尺寸](https://developer.apple.com/documentation/metalkit/mtkview/drawablesize)

**多屏可以直接沿用这一方案。** 两屏独立播放时，每屏选择合适的低分辨率画布。若接受同一雨景，同组共享两张 720p 生产纹理合计约 7.03 MiB，低于两张 4K 的 63.28 MiB。仍应在双屏同时可见时，分别测每屏直绘和共享成图的 GPU 帧时间、进程内存、WindowServer 开销，检查运动时的闪烁和时钟可读性。静态对照仅用于确认像素与视觉取舍。

### 5. 验证顺序与判断依据

1. **先建立当前版本的基线。** 使用同一 Release 构建、供电状态、密度和时钟设置，记录进程 PID、每屏逻辑尺寸、实际 `drawableSize`、呈现帧率、GPU 毫秒/帧的中位数与 P95、进程 physical footprint。另看 WindowServer 的同期变化。GPU 监控百分比保留工具名与口径。用 Metal System Trace 或完成回调中的 `gpuEndTime - gpuStartTime` 观察本应用的 GPU 工作。[Apple 命令缓冲 GPU 耗时](https://developer.apple.com/documentation/metal/mtlcommandbuffer/gpuendtime)
2. **以同时可见的双屏建立主基线。** 首选实际使用的内屏加外屏，另测两块同规格 4K 屏、横竖屏或不同缩放与刷新率组合。分别对照双屏独立直绘、共享状态直绘和共享成图，固定密度、时钟、供电和目标帧率，记录每屏实际呈现帧率与帧间隔 P95、整个进程的 GPU 工作时间及 physical footprint。单屏可见和仅一屏被遮挡分别作对照。再覆盖主屏被遮住、拔掉主屏、双屏恢复、慢屏暂时拿不到 drawable 的情况。
3. **捕捉内存峰值。** 在固定双屏配置下记录 1、4、8 小时的占用。另做 10 次同一显示配置的切换与还原，记录切换前、峰值、恢复到同一配置并静置 1 分钟的占用及存活资源数。
4. **按增长项定位。** 用 Instruments 的 Game Memory 同看 VM Tracker、Metal Resource Events 与 Allocations。若 `IOSurface` 与旧窗口同时增加，先修窗口和显示缓冲生命周期。若 Metal 私有纹理或其他 GPU 资源数上升，按资源创建路径追踪。若增长集中在堆，按代比较存活对象。固定配置长期增长和重配后短暂出现高水位，对应不同修复方向。[Apple 内存分析指南](https://developer.apple.com/documentation/xcode/analyzing-the-memory-usage-of-your-metal-app)
5. **首轮改动分别验收。** 在相同画面上比较裁边前后的 GPU 时间、片元计数与像素差异。显示器复用则比较重配前后的存活实例、内存平台值和恢复第一帧。共享成图须同时满足所有可见屏播放流畅，且对比共享状态直绘有可重复的 GPU 或能耗收益，并记录其内存代价。

**证据范围。** 当前代码通过全部 8 项全屏覆盖几何测试。本机历史 `sample` 文件均标为 0.1.0，其中 16 FPS 渲染样本记录的 physical footprint 为 132.4M、峰值为 132.7M。它们是 CPU 栈采样，缺少本次高水位的 Metal 和内存分项数据。本次执行环境返回 0 个活动显示器，无法创建 Metal 设备。以上字形测量、雨列重放和纹理预算均已在 CPU 侧核对，0.5.1 的 GPU 耗时及 700 MB 峰值归属仍待现场采集。

---

<details>
<summary>早期性能评审及已实施项目（历史记录）</summary>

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

</details>
