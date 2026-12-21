# source-data — 构建源头、筛选规则与验证记录

本目录公开 `zVision` 仓库 `Source/` 与 `demo/` 的原始输入、筛选（裁剪）规则和本轮组装的人工增补记录。zVision **沿用母体的 `Z.*` 单元命名**，没有走 CodeBuilder 导出 + PascalUnitRewriteTool（PRP）改名的流水线，因此本目录没有 `codebuilder/` 与 `pascal-unit-rewriter/` 子目录，`source-data/` 里就是这份构建记录本身。

## 1. 仓库定位

zVision（“Z 视觉”）是 Z 系的**纯视觉**发行库：

- 渲染引擎：`Z.DrawEngine*`（2D 绘制、图表、UI 控件、Coord3D、Node、PictureViewer、H.264 / H.265 / Y4M 帧绘制），FMX / VCL / LCL 后端（LCL 含 OpenGL 画布后端）。
- 光栅系统：`Z.MemoryRaster*`（`TMRaster` 内存光栅、PNG / JPEG / WEBP / JPEG-LS 编解码、60 余个 CVTOOL 图像算子）、`Z.Agg.*`（AggPasMod 矢量光栅化器）。
- 视频编解码：纯 Pascal 的 `Z.h264.*`（解码器、编码器、Reader / Writer）与 `Z.h265.*`（HEVC 解码器、编码器、Reader / Writer）。
- FFmpeg 绑定：`Z.FFMPEG.*`（动态加载绑定、Reader / Writer / Pusher / GPU / ExtractTool / DataMarshal）。
- **不含任何音频支持与 MediaKit**：不包含 `Z.MiniAudio.*`、`Z.Sound.Bass.API.pas`、`SoundInterfaceInBass` 目录、依赖音频的 `Z.FFMPEG.Player1/2/3.pas`，也不包含 MediaKit 应用框架或依赖 Learn 分支的图表单元。

## 2. 原始来源（仅构建记录，绝对路径不进入根 README / llms.txt）

- 基础底本：`<repos>\zAnalysis\Source\`（zAnalysis 的渲染闭包：`Source\` 根 112 文件 + `Source\Render\` 348 文件；来自母体 `<core-lib>\Render` 及 `<core-lib>` 根基础单元，已不含音频单元并通过 Delphi / FPC 编译）。
- 补充闭包：`<core-lib>\ObjectData\Z.ZDB2.Thread.pas`、`Z.ZDB2.Thread.Queue.pas`（拷入 `Source\` 根）。
- H.264：`<core-lib>\h264\`（36 个 `.pas` + `.inc` / `.asm` / `.s` / `.obj`；上游附带汇编器 `yasm.exe` 未纳入）。
- H.265：`<core-lib>\h265\`（17 个 `.pas` + 表 / SIMD 文件）。
- FFmpeg 绑定：`<core-lib>\ffmpeg\` 顶层 `*.pas` / `*.inc`（21 个文件，保留 `Z.FFMPEG.pas`、`Reader` / `Writer` / `Pusher` / `GPU` / `ExtractTool` / `DataMarshal` 与 `Api.*` / `Const` / `Enum` / `Structs` / `Bind` / `Loader` / `Channel` 包含文件）。
- 演示 demo 盘：`<demos>`（Delphi demo 来源）与 `<demos>`（Lazarus demo 来源）；旧套件基线取自 `<repos>\zAnalysis\demo\`。

## 3. Source 筛选（裁剪）规则与删除项

以 zAnalysis 的 `Source/`（渲染闭包）为底，按以下规则处理：

1. **去文档**：删除 `Source/` 下全部 `*.md`（包括 `Source/Render/知识库/` 目录）。
2. **去 Learn 依赖**：删除 `Z.DrawEngine.Chart.Learn.pas` 与 `Z.DrawEngine.Chart.ScriptBoard.pas`（后者引用 `Z.DrawEngine.Chart.Learn`）。
3. **只保留 FFmpeg 非音频绑定**：删除 `Z.FFMPEG.Player1.pas`、`Z.FFMPEG.Player2.pas`、`Z.FFMPEG.Player3.pas`（它们依赖 `Z.Sound.Bass.API` 与 `Z.MiniAudio`）。`Z.FFMPEG.Channel.inc` 为 avutil 结构/常量绑定的一部分，保留。
4. **新增目录**：`Source/h264`（50 文件）、`Source/h265`（26 文件）、`Source/ffmpeg`（21 文件）。
5. **去临时测试**：删除 `Source/Render/_test/`（继承自 zAnalysis 的 c3scene 命令行草稿：`c3scene_test.pas` 与两个构建 cmd，不属于任何套件、未纳入编译）。
6. **校验**：对 `Source/` 全部 `*.pas` / `*.inc` 全文检索 `Z.MiniAudio`、`Z.Sound.Bass`、`Z.SoundInterface`、`Bass_Init`、`MediaKit`，命中 0 个文件。

结果：`Source/` 共 567 个文件，其中 402 个 `.pas` 单元（约 33.1 万行）、133 个 `.inc`、11 个 `.obj`、7 个 `.asm`、5 个 `.s`、2 个 `.rc`、2 个 `.RES`、2 个 `.zFont`、2 个 `.bat`、2 个 `.cmd`、1 个 `.lpk`。按层分布：根目录 59 个 `.pas`（约 13.1 万行）、`Render/` 274 个 `.pas`（约 16.2 万行）、`h264/` 36 个 `.pas`（约 1.53 万行）、`h265/` 17 个 `.pas`（约 0.89 万行）、`ffmpeg/` 7 个 `.pas`（约 0.93 万行）。

## 4. demo 归集规则

- **旧套件（从 zAnalysis 复制）**：Delphi `Render_Demo`（99 台）、`CVTool_Demo`（78 台）、`Chart_Demo`（17 台）；Lazarus `Render_Demo`（110 台）、`CVTool_Demo`（78 台）、`Chart_Demo`（18 台）。其中剔除 8 台依赖 `Z.Learn` / `Z.Industry` 的演示：`_268_SpatialClusterLab`、`_269_SvmLab`、`_271_ImagingLearnIndex`、`_272_TspRouteLab`、`_273_PageRankLab`、`_274_DecisionTreeLab`、`_275_KMeansPaletteLab`、`_276_LearnIndex3`（仅存在于 Render_Demo）。
- **新套件（来自 `<demos>` / Q: 演示盘）**：
  - Delphi `FFMPEG_Demo`（5 台）：`_900_FFmpegVsPascalCodec`、`_901_VclRenderEncodeLab`（VCL）、`_902_DecodePlaybackLab`、`_903_SeekIndexLab`（VCL）、`_904_SeekIndexFMX`，来自 `<demos>\FFMPEG_Demo`。
  - Lazarus `FFMPEG_Demo`（8 台）：`_900`~`_903`、`_904_SeekDirectLab`、`_905_LivePushLab`、`_906_LivePullLab`、`_907_LivePullGL`，来自 `<demos>\FFMPEG_Demo`。
  - Lazarus `h264_demo`（3 台）：`_001_H264_ReaderWriterLab`、`_002_H264_EncoderLab`、`_003_H264_DecoderLab`。
  - Lazarus `h265_demo`（3 台）：`_001_H265_ReaderWriterLab`、`_002_H265_EncoderLab`、`_003_H265_DecoderLab`。
- **复制时排除**：`Binary/`、`Temp/`、`lib/`、`__history/` 及编译产物 `exe / dll / es / mp4 / log / o / ppu`。
- **文档补齐**：每台 demo 均有 `README.md` + `screenshot.jpg`（共 419 台、419 张截图）；每个套件有套件 `README.md`；含 Markdown 表格的旧文档改为平铺列表（仓库全部 `.md` 不使用 Markdown 表格与框线字符）。
- **Lazarus 侧术语改正**：旧文档中来自 FMX 模板的 “Lazarus / FMX” 改为 “Lazarus / LCL”。

合计：**Delphi 4 套 199 台 + Lazarus 6 套 220 台 = 419 台**。每套件一个 `pmmake.pms`（discover 模式，10 个），由 PascalMake 生成 / 矫正全部工程文件：199 个 `.dproj` + 220 个 `.lpi`。`Render_Demo/Lazarus/Common` 里 4 个 GDI 文本探针 `.lpr`（`gdigdi`、`gdigdi2`、`gdigdi3`、`gdiprobe`）不属于 419 台演示，未生成 `.lpi`。

## 5. 工具与路径（构建记录）

- PascalMake：`<core-lib>\pascal_make_tool\bin\pmmake.exe`。单套件修正：`pmmake demo\<Plat>\<Suite>\pmmake.pms`；整树编译：`pmmake --build-tree=<demo 子目录> --jobs=N --mode=Release --log-dir=<日志目录>`。
- FPC / Lazarus：`<Lazarus>\fpc\3.2.2\bin\x86_64-win64\fpc.exe`、`<Lazarus>\lazbuild.exe`。
- Delphi：Embarcadero Studio 37.0（`<ProgramFiles>\Embarcadero\Studio\37.0`）。
- 构建环境：Windows x64，TestHost-1（`<core-lib>` = `\\fileserver\CoreLibrary`，`<demos>` / `<demos>` 为 demo 盘）。

## 6. 验证记录（2026-12-21，Windows x64）

1. **核心单元 FPC 冒烟**：`fpc -Mdelphi -O2 -Sh` 带全部 `Source` 子目录的 `-Fu/-Fi`，一次性编译核心闭包 520,096 行、31.5 秒，退出码 0。
2. **h264_demo 预验**：`pmmake --build-tree=demo\Lazarus\h264_demo --jobs=3 --mode=Release` → `tree=3 ok=3 failed=0`，33.1 秒，3 个 `.exe` 约 13.8 MB / 台。
3. **Lazarus 全树**：`pmmake --build-tree=demo\Lazarus --jobs=8 --mode=Release --log-dir=<日志>` → 枚举 224 个 `.lpi`（220 台演示 + `Render_Demo\Common` 4 个 GDI 文本探针），`tree=224 ok=224 failed=0 skipped=0 jobs=8 elapsed=1067.9s`。之后删除 4 个探针 `.lpi`，仓库内保留 220 个 `.lpi`，220 台演示均产出可执行文件。
4. **Delphi 全树**：`pmmake --build-tree=demo\Delphi --jobs=4 --mode=Release --target=dproj --log-dir=<日志>` → `tree=199 ok=199 failed=0 skipped=0 jobs=4 elapsed=1020.0s`，199 个 `.dproj` 均产出可执行文件。
5. **产物清理**：各套件 `Binary/`、`Temp/` 与中间文件（`.ppu / .o / .a / .exe / .compiled / .res` 等）在拷入 `<repos>\zVision` 前删除，并由 `.gitignore` 排除。
6. **结论**：Delphi 37.0 199/199、FPC 3.2.2 / Lazarus 220/220 全量编译通过；只做编译验证，未逐台运行界面。

踩坑记录：最早 `pmmake.pms` 用 `enumerate '_*\*.dpr'` 写成 `'_*\.dpr'` 导致 projects=0；随后改用 `enumerate` + 共享 `intdir='..\Temp\lib'` 并行编译时 FPC 报 `Compilation raised exception internally / I/O error: File not open`（多进程抢写同一 `.ppu`），且 `${project}` 只有写在 `discover` 块内才会绑定；最终统一改为 `discover '.'` + `intdir='..\Temp\lib\${project}'`，10 个套件重新生成后全部成功。