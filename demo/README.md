# 示例工程与文档体系（demo/）

本目录收录 zVision 在 Delphi 与 FPC / Lazarus 两个平台上的全部可运行示例：Delphi 4 套 199 台、Lazarus 6 套 220 台，合计 419 台 demo。每台 demo 都保留源码目录，并配齐 `README.md`（用途、源码入口、编译方式）与 `screenshot.jpg`（界面截图）；每个套件还有自己的总索引 `README.md`，仓库根目录的 README 最下方铺开了全部 419 张截图。

## 目录组织

- `Delphi/`：Delphi（FMX / VCL）工程，共 199 台，分布为 Render_Demo 99、CVTool_Demo 78、Chart_Demo 17、FFMPEG_Demo 5。
- `Lazarus/`：FPC / Lazarus（LCL）工程，共 220 台，分布为 Render_Demo 110、CVTool_Demo 78、Chart_Demo 18、FFMPEG_Demo 8、h264_demo 3、h265_demo 3。
- 每套目录下的 `Common/` 是公共单元，`pmmake.pms` 是该套件的 PascalMake 脚本；`_数字_名称/` 是单台 demo。

## 文档与截图约定

每台 demo 目录内的 `README.md` 写明编号、套件、平台、用途说明、源码入口与编译命令，并嵌入同目录的 `screenshot.jpg`。套件级的 `README.md` 给出该套全部 demo 的索引和一句话说明。随 Chart_Demo 附带的 35 篇说明文档保留为各目录下的 `NOTES.md`，已由对应 `README.md` 链接。

截图来自 `<demos>`/Q: 两个源目录的 `Binary/` 运行截屏；FFmpeg 套件的截图取自 Lazarus 侧演示的 `screen.png` 或帧抓拍，Delphi 侧第 904 台的截图取自同编号 Lazarus 版面，这些均在对应 `README.md` 中注明。截图统一压缩为宽 720 px 的 JPEG，既保留可读性，也避免仓库体积膨胀。

## 用 PascalMake 生成工程与编译

每个平台、每个套件的根目录都有一个 `pmmake.pms`。脚本用 PascalMake（pmmake）的 `discover '.'` 扫描本套件下的 `.dproj` / `.lpi`，缺失的自动生成、已有的自动矫正，写入相对单元搜索路径、输出目录与构建模式，不写任何盘符绝对路径（Delphi `FFMPEG_Demo` 为 FMX / VCL 混合套件，用 `kind=auto` 按 `.fmx` / `.dfm` 判定）。典型用法：

```
pmmake demo\Delphi\Render_Demo\pmmake.pms --build --mode=Release
pmmake demo\Lazarus\Render_Demo\pmmake.pms --build --mode=Release
```

生成的项目文件默认包含 Debug 与 Release 两种构建模式（默认 Release），Release 可执行文件写入各套件的 `Binary/`，中间文件写入 `Temp/lib/<工程名>/`。

## 六套示例是什么

- **Render_Demo**：Z 轴渲染引擎的可运行验证套件，覆盖光栅、AGG 抗锯齿矢量、DrawEngine 2D/3D、ZUI 控件、图表与 ScriptChart。 Delphi 99 台、Lazarus 110 台；索引见 [Delphi](Delphi/Render_Demo/README.md) 与 [Lazarus](Lazarus/Render_Demo/README.md)。
- **CVTool_Demo**：计算机视觉工具演示，对应 Z.MemoryRaster.CVTOOL.* 的 60 个单元：阈值、滤波、边缘、形态学、特征、模板匹配、光流、二维码等。 Delphi 78 台、Lazarus 78 台；索引见 [Delphi](Delphi/CVTool_Demo/README.md) 与 [Lazarus](Lazarus/CVTool_Demo/README.md)。
- **Chart_Demo**：Z.DrawEngine.Chart.* 图表族演示：2D/3D 图表、趋势与分布、金融与仪表板、主题、压力测试、数据分析与 ScriptChart。 Delphi 17 台、Lazarus 18 台；索引见 [Delphi](Delphi/Chart_Demo/README.md) 与 [Lazarus](Lazarus/Chart_Demo/README.md)。
- **FFMPEG_Demo**：Z.FFMPEG 与 Z.H264 / Z.H265 编解码联动演示：FFmpeg 与 Pascal 编解码器对照、离屏渲染编码、解码回放、随机访问索引与寻址、直播推流 / 拉流与 OpenGL 呈现。 Delphi 5 台、Lazarus 8 台；索引见 [Delphi](Delphi/FFMPEG_Demo/README.md) 与 [Lazarus](Lazarus/FFMPEG_Demo/README.md)。
- **h264_demo**：Z.H264 纯 Pascal 编码器与解码器演示：读写往返、编码器与解码器参数实验台。 仅 Lazarus 3 台；索引见 [Lazarus](Lazarus/h264_demo/README.md)。
- **h265_demo**：Z.H265（HEVC）纯 Pascal 编码器与解码器演示：读写往返、编码器与解码器参数实验台。 仅 Lazarus 3 台；索引见 [Lazarus](Lazarus/h265_demo/README.md)。

## 截图总览

全部 419 张 demo 截图（Delphi 199 张 + Lazarus 220 张）集中在仓库根目录 [README.md](../README.md) 的“完整截图”一节，按平台与套件分组铺开。