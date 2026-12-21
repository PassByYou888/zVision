# zVision 架构与单元地图

zVision 是 Z 系的纯视觉发行库，全部代码为 Object Pascal，兼容 Delphi 与 FPC（Lazarus），沿用母体 `Z.*` 单元命名，整体按 GPL-3.0 分发。本页说明 `Source/` 的分层、各目录的职责、平台后端的归属，以及本轮“只留视觉、剔除音频与 MediaKit”的边界。

## 分层总览

```mermaid
flowchart TB
  subgraph APP["调用方 / 演示"]
    D419["demo/ 419 台（Delphi 199 · Lazarus 220）"]
  end
  subgraph BACKEND["界面后端（按平台择一）"]
    FMX["DrawInterfaceInFMX：Z.DrawEngine.FMX / SlowFMX / ControlBoxForFMX"]
    VCL["DrawInterfaceInVCL：Z.DrawEngine.VCL"]
    LCL["LCLDrawEngineControl / LCLDrawEngineImage / LCL_Opengl"]
  end
  subgraph RENDER["渲染与光栅（Source/Render）"]
    DE["Z.DrawEngine、Chart.*、ScriptChart.*、UI.*、Coord3D、Node、PictureViewer"]
    RASTER["Z.MemoryRaster、PNG / JPEG / WEBP / JLS、CVTOOL.*"]
    AGG["Z.Agg.* 矢量光栅化器"]
  end
  subgraph CODEC["视频编解码与 FFmpeg 绑定"]
    H264["Source/h264：Z.h264.* + Z.DrawEngine.H264 / Y4M"]
    H265["Source/h265：Z.h265.* + Z.DrawEngine.H265"]
    FF["Source/ffmpeg：Z.FFMPEG.*（动态绑定）"]
  end
  subgraph BASE["基础闭包（Source 根，59 个单元）"]
    CORE["Z.Core、Z.PascalStrings、UPascalStrings、Z.MemoryStream、Z.ListEngine、Z.Geometry2D / 3D、Z.ZDB / ZDB2、Z.Cipher / MD5 / AES、Z.LZ4 / Snappy / Compress、Z.Parsing、Z.Json 等"]
  end
  D419 --> BACKEND --> DE
  D419 --> CODEC
  DE --> RASTER
  DE --> AGG
  DE --> H264
  DE --> H265
  H264 --> RASTER
  H265 --> RASTER
  FF --> RASTER
  RENDER --> BASE
  CODEC --> BASE
```

## Source 根目录（59 个 `.pas`，约 13.1 万行）

母体 Z 基础闭包，给渲染、光栅与编解码单元提供最小依赖，不含任何界面代码：

- 核心运行时：`Z.Core`、`Z.PascalStrings`、`Z.UPascalStrings`、`Z.UnicodeMixedLib`、`Z.MemoryStream`、`Z.ListEngine`、`Z.Status`、`Z.Status.Exception`、`Z.FPC.GenericList`、`Z.HashList.Templet`、`Z.HashHours.Templet`、`Z.HashMinutes.Templet`、`Z.Matched.Templet`、`Z.OpCode`、`Z.FragmentBuffer`、`Z.Opti`、`Z.Expression`、`Z.Expression.Sequence`、`Z.Number`、`Z.Int128`、`Z.UReplace`、`Z.Parsing`、`Z.TextDataEngine`、`Z.DFE`、`Z.Notify`、`Z.Diagnostics`、`Z.Cadencer`、`Z.LinearAction`、`Z.MovementEngine`、`Z.BulletMovementEngine`、`Z.Instance.Tool`、`Z.ShellRunner`、`Z.MediaCenter`（媒体/对象数据管理辅助，不含音频设备）。
- 几何：`Z.Geometry.Low`、`Z.Geometry2D`、`Z.Geometry3D`、`Z.Geometry.Rotation`、`Z.Line2D.Templet`。
- 存储与对象数据：`Z.ZDB`、`Z.ZDB.HashField`、`Z.ZDB.HashItem`、`Z.ZDB.ItemStream`、`Z.ZDB.ObjectData`、`Z.ZDB2`、`Z.ZDB2.FileEncoder`、`Z.ZDB2.Thread`、`Z.ZDB2.Thread.Queue`；JSON：`Z.Json`、`Z.Delphi.JsonDataObjects`。
- 压缩与校验：`Z.LZ4`、`Z.Snappy`、`Z.Compress`、`Z.MD5`、`Z.AES`、`Z.Cipher`、`Z.IOThread`。

## Source/Render（274 个 `.pas` + 67 个 `.inc` 与资源，约 16.2 万行）

- **光栅容器**：`Z.MemoryRaster.pas`（`TMRaster`、像素格式、字体与文本栅格化、几何绘制），`Render/` 同层另带 67 个 `.inc` 片段与 2 个位图字体资源（`MemoryRaster_DefaultFont.RES`、`MemoryRaster_LargeFont.RES` 及 `.zFont`）。`Z.MemoryRaster.DocumentTextDetector`、`Z.MemoryRaster.MorphologyExpression`、`Z.MemoryRaster.Motion`、`Z.ZDB2.Raster` 为光栅相关扩展。
- **内存图像编解码**：`Z.MemoryRaster.PNG.pas` + `PNG.*.inc` 8 个；`Z.MemoryRaster.JPEG.*` 11 个单元（IJG 派生）；`Z.MemoryRaster.WEBP.pas` + `WEBP.*.inc` 11 个（libwebp 派生）；`Z.JLS.*` 10 个单元（JPEG-LS）。
- **图像处理 / 计算机视觉**：`Z.MemoryRaster.CVTOOL.*` 60 个单元——阈值、滤波、高斯、双边、Canny、直方图、颜色、形态学、距离变换、连通域、轮廓、霍夫变换、角点（FAST / Harris 等）、特征（SIFT / SURF / ORB / BRISK / HOG）、模板匹配、形状匹配、光流、相位相关、GrabCut、KMeans、分割、Inpaint、CLAHE、Remap / Warp、二维码与条码、几何与单应、标定、矩、统计等。
- **矢量光栅化器**：`Z.Agg.*` 共 134 个单元——AGG 2.4 的 Archimedes Pascal 移植（AggPasMod）：路径存储与生成器、描边、扫描线光栅化器、裁剪、渐变、图案、混合、像素格式适配（20 余个 `Z.Agg.PixelFormat*.inc`）、仿射/透视/变形变换。
- **渲染引擎**：`Z.DrawEngine` 及扩展：
  - 基础 2D 绘制、节点树 `Z.DrawEngine.Node`、框选工具 `BoxListTool`、图片查看器 `PictureViewer`。
  - 图表族 `Z.DrawEngine.Chart.*` 31 个单元：折线、面积、柱状、散点、饼图、圆环 3D、蜡烛图、箱线图、直方图、热力图、ROC、误差棒、层级图、3D 表面/实体/深度投影、坐标轴、图例、组合、场景、数据、主题与窗口。
  - 脚本图表 `Z.DrawEngine.ScriptChart.*` 3 个单元 + 11 个 `.inc`：文档解析、布局、渲染、拾取与主题（依赖 Learn 的 `Z.DrawEngine.Chart.Learn` 与 `Z.DrawEngine.Chart.ScriptBoard` 已移除）。
  - 三维坐标 `Z.DrawEngine.Coord3D` / `Coord3D.Scene`。
  - 控件系统 `Z.DrawEngine.UI.*` 12 个单元：App、Window、Core、Widgets、List、Combo、Text、Image、Popup、Anim、Theme、Types。

### 界面后端目录（按平台归属）

- `DrawInterfaceInFMX/`：`Z.DrawEngine.FMX`、`Z.DrawEngine.SlowFMX`、`Z.DrawEngine.ControlBoxForFMX`、`Z.DrawEngine.FMXCharacterMapBuilder`——Delphi FMX。
- `DrawInterfaceInVCL/`：`Z.DrawEngine.VCL`——Delphi VCL。
- `LCLDrawEngineControl/`：`Z.DrawEngine.LCL.Control`；`LCLDrawEngineImage/`：`Z.DrawEngine.LCL.Image`——Lazarus / FPC LCL。
- `LCL_Opengl/`：`Z.DrawEngine.LCL.OpenGL` 与 Lazarus 包 `ZDrawEngineLCLOpenGL.lpk`——LCL 的 OpenGL 画布后端（演示工程需要 `LazOpenGLContext` 包）。

## Source/h264（50 文件：36 个 `.pas`，约 1.53 万行，含 `.asm/.s/.obj` SIMD）

纯 Pascal 的 H.264 / AVC 编解码器：解码器（`Z.h264.dec.*`：BitStream、Decoder、Macroblock、Params、Recon、VLC）、编码器（`Z.h264.Encoder`、`MB_encoder`、`Motion_est`、`motion_est_search`、`RateControl`、`Transquant`、`Intra_pred`、`inter_pred`、`Loopfilter`）、比特流与参数集（`Z.h264.BitStream`、`Parameters`、`tables`、`VLC`、`stream`）、Reader / Writer（含 Y4M 封装）、帧与像素库（`Z.h264.Frame`、`Image_LIB`、`Pixel_LIB`、`Platform.inc`）、x64 SIMD 源码（`h264_simd_x64.s`、`pixel_4x4_x64.s`、`frame_x64.asm`、`intra_pred_x64.asm`、`motion_comp_x64.asm`、`pixel_x64.asm` 及对应 `.obj`），以及渲染桥接 `Z.DrawEngine.H264`、`Z.DrawEngine.Y4M`。

## Source/h265（26 文件：17 个 `.pas`，约 0.89 万行，含 `.asm/.s/.obj` SIMD）

纯 Pascal 的 H.265 / HEVC 编解码器（8-bit 4:2:0 子集）：解码器（`Z.h265.Decoder`、`CABAC`、`Residual`、`IntraPred`、`InterPred`、`Deblock`、`Transform`、`Params`）、编码器（`Z.h265.Encoder`、`Writer`）、Reader / Writer、表（`Z.h265.Tables`、`Z.h265.CABACDec.Data.inc` 等）、SIMD（`Z.h265.Simd` + `h265_*_x64.*`），以及渲染桥接 `Z.DrawEngine.H265`。

## Source/ffmpeg（21 文件：7 个 `.pas` + 14 个 `.inc`，约 0.93 万行）

FFmpeg 9.0.2 动态库的 Pascal 绑定（不随仓库分发 FFmpeg 二进制）：`Z.FFMPEG.pas` 汇总、`Z.FFMPEG.Loader.inc` / `Bind.inc` 动态加载，`Api.AvCodec / AvFormat / AvUtil / AvFilter / AvDevice / SwScale / SwResample / Hw`、`Const / Enum / Structs / Channel` 常量与结构；上层封装 `Z.FFMPEG.Reader`（解封装 + 解码）、`Z.FFMPEG.Writer`（编码 + 封装）、`Z.FFMPEG.Pusher`（推流）、`Z.FFMPEG.GPU`（硬件加速）、`Z.FFMPEG.ExtractTool`、`Z.FFMPEG.DataMarshal`。音频播放器 `Z.FFMPEG.Player1/2/3` 因依赖 `Z.Sound.Bass.API` / `Z.MiniAudio` 已剔除。

ABI 主版本：avutil 61 / avcodec 63 / avformat 63 / avfilter 12 / avdevice 63 / swscale 10 / swresample 7（FFmpeg 9.0.2）。

## 界面后端与编译器矩阵

- FMX / VCL 后端（`Z.DrawEngine.FMX`、`SlowFMX`、`ControlBoxForFMX`、`VCL`）随 Delphi FMX / VCL 演示使用，由 Delphi 37.0 编译；不放入 FPC 单元搜索路径。
- LCL 后端（`LCL.Control`、`LCL.Image`、`LCL.OpenGL`）随 Lazarus 演示使用，由 FPC 3.2.2 + Lazarus LCL 编译；不放入 Delphi 工程。
- 非界面单元（Source 根、Render 非后端部分、h264、h265、ffmpeg）为双编译器共用，演示套件的 `pmmake.pms` 统一把它们列入 `unitpath`。

## 不在本仓库的内容

- 音频：`Z.MiniAudio.*`、`Z.Sound.Bass.API`、`SoundInterfaceInBass`、`Z.FFMPEG.Player1/2/3`。
- 应用框架：MediaKit。
- 依赖 Learn 的分支：`Z.DrawEngine.Chart.Learn`、`Z.DrawEngine.Chart.ScriptBoard` 及 8 台 Learn 演示。
- zAnalysis 的分析层：`Source/Learn/`（142 个 `.pas`）以及 `Industry_Demo`（187 台）、`Learn_Demo`（38 台）两套演示。

筛选过程与计数见 [`../source-data/README.md`](../source-data/README.md)。