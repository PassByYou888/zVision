# zVision

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [zpascal.net/capabilities.html?cat=vision](https://zpascal.net/capabilities.html?cat=vision) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/zVision/issues)


> **开发理念：以人类为中心，借助 AI 的力量。** 老张的所有项目都坚持这一原则：离开 AI 之后，人类仍然可以胜任并接手现有的开发。例如，你现在使用一个仓库的代码继续开发，可以完全脱离 AI，依靠源码、文档和常规工程流程独立完成；AI 只是加速开发的力量，不是接手项目的门槛。

> 中文版：README.md | English version: [README_en.md](README_en.md)

**Z 视觉（zVision）是 Z 系的纯视觉开源发行库：纯 Object Pascal（Delphi / FPC-Lazarus）实现的渲染引擎、光栅系统、图像处理算子、纯 Pascal H.264 / H.265 编解码器与 FFmpeg 9.0.2 动态绑定，沿用母体 `Z.*` 单元命名，不含任何音频支持与 MediaKit，GPL-3.0 许可证。**

> **如果要下载 FFmpeg 9.0.2 预编译动态库，去 GitHub Releases 下载：<https://github.com/PassByYou888/zVision/releases>。** 预编译库不放在源码树中；同一套预编译库也发布在 [Z-Raster Releases v1.0.0](https://github.com/PassByYou888/Z-Raster/releases/tag/v1.0.0)，ABI 完全相同，可以直接使用。

---

## 这个仓库有什么用

- **光栅系统**：`Z.MemoryRaster`（`TMRaster` 内存光栅容器、像素格式、字体与文本栅格化、几何绘制）、内置 PNG / JPEG / WEBP / JPEG-LS 编解码，以及 `Z.MemoryRaster.CVTOOL.*` 60 个图像处理与计算机视觉算子单元（滤波、形态学、边缘、角点、特征匹配、光流、分割、二维码等）。
- **矢量光栅化器**：`Z.Agg.*` 共 134 个单元，AGG 2.4 的 Pascal 移植（AggPasMod）：路径、描边、扫描线、裁剪、渐变、图案过滤、像素格式适配。
- **渲染引擎**：`Z.DrawEngine` 提供 2D 绘制、`Z.DrawEngine.Chart.*` 31 个单元的图表族、`Z.DrawEngine.ScriptChart.*` 脚本图表、`Z.DrawEngine.Coord3D*` 三维坐标、`Z.DrawEngine.UI.*` 控件与窗口系统、`Z.DrawEngine.Node` / `PictureViewer` / `BoxListTool`，以及 FMX / VCL / LCL（含 OpenGL）三种界面后端。
- **纯 Pascal 视频编解码**：`Source/h264`（解码器、编码器、Reader / Writer、Y4M、x64 SIMD 汇编）与 `Source/h265`（HEVC 解码器、编码器、Reader / Writer、x64 SIMD）。
- **FFmpeg 绑定**：`Source/ffmpeg` 的 `Z.FFMPEG.*` 动态加载 FFmpeg 9.0.2 动态库，提供 Reader（解封装解码）、Writer（编码封装）、Pusher（推流）、GPU（硬件加速）、ExtractTool、DataMarshal。
- **419 台可运行演示**：Delphi 4 套 199 台 + Lazarus 6 套 220 台，每台都有 `README.md` 与 `screenshot.jpg`，全部截图平铺在本文件末尾。
- **只做视觉**：没有 MediaKit，没有 MiniAudio，没有 BASS，没有 `Z.Sound.*` / `SoundInterface`，也没有依赖音频的 FFmpeg 播放器单元；`Source/` 全量检索音频后端符号命中 0 个文件。

### 适用场景

- 在 Delphi（FMX / VCL）或 Lazarus / FPC（LCL）桌面程序中嵌入自绘控件、2D / 3D 矢量渲染与数据可视化图表。
- 需要纯 Pascal、无外部运行时依赖的图像编解码、栅格化与 CV 算子处理。
- 需要把 H.264 / H.265 码流解码成光栅帧直接进渲染管线，或用 FFmpeg 处理容器、编码、解码、推拉流。
- 把视觉能力作为独立层使用，而不引入 MediaKit 的应用框架和音频栈。

### 与 zAnalysis、Z-Raster 的关系

- **zAnalysis**：统计学与数据分析库（`Source/Learn` 与 Learn_Demo / Industry_Demo 等）。zVision 的 `Source` 以 zAnalysis 的渲染闭包（`Source/Render` 与基础闭包）为底，沿用其 `Source/` + `demo/<平台>/<套件>/_编号_名称/` 布局、每台 demo 一份 README + 截图、PascalMake 统一生成工程的文档体系。
- **Z-Raster**：光栅与渲染库的“全量”版本，经 CodeBuilder 导出 + PRP 改名为 `ZR.*`，仍带音频组件（MiniAudio、BASS、Player）。zVision 不做改名（保留 `Z.*`），额外加入 `h264` / `h265` / `ffmpeg` 三个目录与对应 demo 套件，并彻底剔除音频与 MediaKit。

---

## 仓库里有什么

- `Source/` —— 567 个文件：402 个 `.pas` 单元（约 33.1 万行 Pascal），133 个 `.inc`，以及 `.asm / .s / .obj` SIMD 源码、位图字体资源 `.RES / .zFont`、`.rc`、Lazarus 包 `.lpk`。按层分为：根目录 59 个 `.pas`（约 13.1 万行，基础闭包）、`Render/` 274 个 `.pas`（约 16.2 万行，光栅 / 编解码 / CVTOOL / AGG / DrawEngine 与后端）、`h264/` 36 个 `.pas`（约 1.53 万行）、`h265/` 17 个 `.pas`（约 0.89 万行）、`ffmpeg/` 7 个 `.pas` + 14 个 `.inc`（约 0.93 万行）。
- `demo/` —— 419 台演示（Delphi 199 台 + Lazarus 220 台），每套件有 `pmmake.pms`、`Common/`、`README.md`，每台有 `README.md` 与 `screenshot.jpg`。总索引见 [demo/README.md](demo/README.md)。
- `docs/ARCHITECTURE.md` —— 分层架构、各目录职责、后端归属与剔除清单。
- `source-data/README.md` —— 构建源头、筛选规则、工具路径与验证记录。
- `LICENSE` —— GPL-3.0 全文；`THIRD_PARTY_NOTICES.md` —— 第三方组件与风险提示；`LICENSES/` —— 第三方许可全文；`llms.txt` —— 面向大语言模型的仓库索引。

---

## 体系结构

```mermaid
flowchart TB
  DEMO["demo/ 419 台（Delphi 199 · Lazarus 220）"] --> BACKEND
  DEMO --> CODEC
  subgraph BACKEND["界面后端（按平台择一）"]
    B1["FMX / VCL（Delphi）"]
    B2["LCL Control / Image / OpenGL（Lazarus）"]
  end
  BACKEND --> DE["渲染引擎 Z.DrawEngine*：2D、Chart.*、ScriptChart.*、UI.*、Coord3D"]
  DE --> RASTER["光栅系统 Z.MemoryRaster*：PNG / JPEG / WEBP / JPEG-LS、CVTOOL.* 60 单元"]
  DE --> AGG["矢量光栅化 Z.Agg.* 134 单元"]
  DE --> H264["Source/h264：Z.h264.* 编解码 + Reader / Writer"]
  DE --> H265["Source/h265：Z.h265.* 编解码 + Reader / Writer"]
  subgraph CODEC["视频与容器"]
    H264
    H265
    FF["Source/ffmpeg：Z.FFMPEG.* Reader / Writer / Pusher / GPU"]
  end
  CODEC --> RASTER
  RASTER --> BASE["基础闭包（Source 根 59 单元）：Z.Core、Z.PascalStrings、Z.MemoryStream、Z.Geometry2D / 3D、Z.ZDB2、Z.Cipher 等"]
  AGG --> BASE
```

- **基础闭包**：`Z.Core`、`Z.PascalStrings`、`Z.UPascalStrings`、`Z.MemoryStream`、`Z.ListEngine`、`Z.Geometry2D / 3D`、`Z.ZDB* / Z.ZDB2*`、`Z.Cipher / Z.MD5 / Z.AES`、`Z.LZ4 / Z.Snappy / Z.Compress`、`Z.Json` 等，提供最小依赖。
- **光栅系统**：光栅容器 `Z.MemoryRaster`、图像编解码（PNG / JPEG / WEBP / JLS）、CVTOOL 算子、AGG 矢量光栅化。
- **渲染引擎**：2D 绘制、图表族、脚本图表、三维坐标、UI 控件系统、图片查看器；后端 `DrawInterfaceInFMX`、`DrawInterfaceInVCL`（Delphi），`LCLDrawEngineControl`、`LCLDrawEngineImage`、`LCL_Opengl`（Lazarus）。
- **视频编解码**：纯 Pascal H.264 / H.265 编解码器与 `Z.DrawEngine.H264 / H265 / Y4M` 渲染桥接。
- **FFmpeg 绑定**：`Z.FFMPEG.*` 动态加载 FFmpeg 9.0.2（ABI 主版本 avutil 61 / avcodec 63 / avformat 63 / avfilter 12 / avdevice 63 / swscale 10 / swresample 7）。

单元级清单见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

---

## 演示：419 台可运行 demo

`demo/` 收录 Delphi 与 Lazarus 两个平台共 419 台演示，全部保留源码、`.dproj` / `.lpi` 工程文件、`README.md` 与 `screenshot.jpg`；全部截图铺在本文末尾的「完整截图」一节。

- **Render_Demo**（Delphi 99 台、Lazarus 110 台）：渲染引擎与光栅系统实验台，覆盖 2D 图元、矢量路径、排版、程序化纹理、三维线框、图像编解码质量、ZUI 控件、图表与 ScriptChart、LCL OpenGL 窗口等。
- **CVTool_Demo**（Delphi 78 台、Lazarus 78 台）：对应 `Z.MemoryRaster.CVTOOL.*` 的 60 个单元，阈值、滤波、边缘、形态学、特征、模板匹配、光流、二维码等逐项演示。
- **Chart_Demo**（Delphi 17 台、Lazarus 18 台）：`Z.DrawEngine.Chart.*` 图表族——折线 / 面积 / 柱状 / 饼图 / 散点 / 蜡烛 / 箱线 / 热力图 / ROC / 直方图 / 3D 表面与实体 / 仪表盘 / 主题 / 压力测试。
- **FFMPEG_Demo**（Delphi 5 台、Lazarus 8 台）：FFmpeg 9.0.2 与纯 Pascal 编解码器对照、VCL 渲染编码、解码回放、随机访问索引与寻址、直播推流 / 拉流、OpenGL 呈现。
- **h264_demo**（Lazarus 3 台）：纯 Pascal H.264 读写往返、编码器与解码器参数实验台。
- **h265_demo**（Lazarus 3 台）：纯 Pascal H.265（HEVC）读写往返、编码器与解码器参数实验台。

每个套件的根目录有一个 `pmmake.pms`（PascalMake 的 `discover` 模式），负责生成 / 矫正该套件全部工程文件并统一单元搜索路径：

```
pmmake demo\Lazarus\h264_demo\pmmake.pms --build --mode=Release
pmmake demo\Delphi\Render_Demo\pmmake.pms --build --mode=Release
```

整树编译用 `pmmake --build-tree=<demo 子目录> --jobs=N --mode=Release`。也可以直接用 Delphi 37 打开 `.dproj`，或用 Lazarus 打开 `.lpi`。每台演示的用途、点击路径与编译方式见其 `README.md`，总索引见 [demo/README.md](demo/README.md)。

---

## 下载 FFmpeg 9.0.2 预编译库

`Source/ffmpeg/Z.FFMPEG.*` 绑定的是 **FFmpeg 9.0.2**（avutil 61 / avcodec 63 / avformat 63 / avfilter 12 / avdevice 63 / swscale 10 / swresample 7）。动态库不放入源码树：**去 GitHub Releases 下载 <https://github.com/PassByYou888/zVision/releases>，或使用 [Z-Raster v1.0.0](https://github.com/PassByYou888/Z-Raster/releases/tag/v1.0.0) 的同 ABI 预编译包。**

- 平台单包：`win64`、`win32`、`winarm64`、`linux64`、`linux-arm64`、`linux-loongarch64`、`freebsd-x64`、`macos-x64`、`macos-arm64`、`android-arm64`（`.7z`）。
- 使用方式：解压后调用 `Load_ffmpeg('<解压目录>/<平台>')`，或把该平台目录中的 7 个动态库放到可执行文件同目录或 `PATH`。
- `win64` 为 gyan.dev 官方完整构建（含 libx264 / libx265）；其余平台为 `--enable-gpl --enable-libx264` 自构建。预编译库按 GPL v3 分发，包内附 `LICENSE.txt`、`README.md`、`SHA256SUMS.txt`。
- 仓库里的 FFMPEG_Demo（如 `_900_FFmpegVsPascalCodec`）需要这套 win64 动态库才能运行联调部分；纯 Pascal 的 h264_demo / h265_demo 不依赖 FFmpeg。

---

## 仓库结构与使用

- `Source/` —— 全部 `Z.*` 单元与资源（567 个文件）。
- `demo/` —— 419 台演示的源码、工程文件、`pmmake.pms`、`README.md`、`screenshot.jpg`。
- `docs/ARCHITECTURE.md` —— 架构与单元地图。
- `source-data/README.md` —— 构建源头、筛选规则与验证记录。
- `LICENSE`、`THIRD_PARTY_NOTICES.md`、`LICENSES/`、`llms.txt`、`README.md`、`README_en.md`。

### 最小接入

把需要的 `Source` 子目录加入编译器的单元搜索路径（Delphi 的 Library Path 或 FPC 的 `-Fu` / `-Fi`），在工程 `uses` 中引用即可：

```pascal
uses
  Z.MemoryRaster, Z.MemoryRaster.PNG, Z.DrawEngine, Z.Geometry2D;

var
  R: TMRaster;
begin
  R := TMRaster.Create;
  try
    R.LoadFromFile('input.png');
    R.SaveToJpegYCbCrFile('output.jpg', 85);
  finally
    R.Free;
  end;
end.
```

- 单元搜索路径：`Source`、`Source/Render`、`Source/h264`、`Source/h265`、`Source/ffmpeg`，再加当前平台的界面后端目录（Delphi：`DrawInterfaceInFMX`、`DrawInterfaceInVCL`；Lazarus：`LCLDrawEngineControl`、`LCLDrawEngineImage`、`LCL_Opengl`）。
- 单元内部以 `{$I Z.Define.inc}` 引入统一编译开关；FPC 下建议使用 Delphi 模式（`-Mdelphi`），各演示的工程文件已按此配置。
- 视频解码到光栅：`Z.h264.Reader` / `Z.h265.Reader` / `Z.FFMPEG.Reader` 产出帧后可交给 `Z.DrawEngine.H264` / `H265` / `Y4M` 或 `Z.MemoryRaster` 绘制与保存。

---

## 构建与验证

本仓库当前版本的编译验证全部在 Windows x64 上完成（Delphi 37.0 Win64，FPC 3.2.2 + Lazarus，PascalMake `pmmake`）：

- **核心单元冒烟**：FPC 3.2.2（Delphi 模式）把 `Source` 根、`Source/Render` 非界面部分、`Source/h264`、`Source/h265`、`Source/ffmpeg` 的核心单元一次性编译通过（520,096 行，31.5 秒，退出码 0）。
- **419 台演示全量编译（Release，整树 `pmmake --build-tree=<demo 子目录> --mode=Release`）**：
  - Delphi 37.0：`tree=199 ok=199 failed=0 skipped=0 jobs=4 elapsed=1020.0s`（Render_Demo 99、CVTool_Demo 78、Chart_Demo 17、FFMPEG_Demo 5），199 台全部产出可执行文件。
  - FPC 3.2.2 / Lazarus：枚举到 224 个 `.lpi`（220 台演示 + `Render_Demo\Common` 下 4 个 GDI 文本探针，探针不纳入仓库）`tree=224 ok=224 failed=0 skipped=0 jobs=8 elapsed=1067.9s`；220 台演示全部产出可执行文件（Render_Demo 110、CVTool_Demo 78、Chart_Demo 18、FFMPEG_Demo 8、h264_demo 3、h265_demo 3）。
  - 工程文件由 10 个 `pmmake.pms` 统一生成 / 矫正：199 个 `.dproj` + 220 个 `.lpi`，全部使用相对单元搜索路径。
- **只做编译验证**：419 台演示未逐台运行；截图来自 `<demos>` / Q: 源 demo 盘的历史运行记录（Delphi 侧第 904 台借用同编号 Lazarus 版面，已在对应 README 注明）。构建产物（`Binary/`、`Temp/`）不入库。

---

## 项目状态与边界

- 当前 `Source/` 共 567 个文件、402 个 `.pas` 单元、约 33.1 万行 Pascal；`Z.*` 为唯一的单元命名空间，不含任何音频单元（全量检索 `Z.MiniAudio / Z.Sound.Bass / Z.SoundInterface / Bass_Init / MediaKit` 命中 0 个文件）。
- 已验证：Windows x64 上 FPC 3.2.2（Delphi 模式）核心单元冒烟编译通过，Delphi 37.0 与 FPC 3.2.2 / Lazarus 对 419 台演示的编译结果见上一节。
- 未实测：Linux / macOS / 移动平台，Delphi 旧版本（XE 系列等），FMX / VCL 后端在 FPC 下、LCL 后端在 Delphi 下，以及演示的运行期界面功能（只做编译验证，界面截图来自源 demo 盘的历史运行记录）。
- FFmpeg 绑定需要目标系统提供匹配的 FFmpeg 9.0.2 动态库；H.264 / H.265 为纯 Pascal 实现，x64 SIMD 路径使用仓库内的 `.asm / .s / .obj`。

---

## 第三方组件、许可与风险提示

- 仓库根目录 `LICENSE` 为 **GNU General Public License v3.0 or later（GPL-3.0-or-later）**；再分发或修改需遵守其条款。
- `Z.Agg.*`（AGG 2.4 / AggPasMod）、`Z.JLS.*`（pascal_jls MIT / CharLS BSD-3-Clause）、`Z.MemoryRaster.JPEG.*`（IJG）、`Z.MemoryRaster.WEBP.*`（libwebp，BSD-3-Clause）、`Z.h264.*`（Z-H264 / Fev，GPL-3.0-or-later）、`Z.h265.*`（FFmpeg HEVC 派生，LGPL-2.1-or-later；+ Z-H265）、JsonDataObjects（MIT）、mbed TLS Blowfish（Apache-2.0）、MD5 汇编（MPL-2.0 或 LGPL-3.0-or-later）、Serpent 参考实现（上游未附明确许可，列为残余风险）等第三方来源、版权与许可全文见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) 与 [`LICENSES/`](LICENSES/)。
- **OpenCV 归属（CVTool 60 单元）**：60 个 `Z.MemoryRaster.CVTOOL.*` 单元中有 57 个文件头引用 OpenCV `modules/...` 路径或标注 `Ported from`；适用 OpenCV 4.x **Apache-2.0**（早期 3.x 为 BSD-3-Clause），需保留 OpenCV 版权、NOTICE、修改声明与许可全文（`LICENSES/Apache-2.0.txt` 已收录）。
- **历史 AES / Int128**：`Source/Z.AES.pas` 与 `Source/Z.Int128.pas` 仍保留 EldoS / Alexander Ionov 与 eStreamSoftware/delphi-int128 的历史来源注释，尚未替换为洁净重写实现，列为残余归属风险。
- **H.264（AVC）与 H.265（HEVC）是受专利保护的视频编码标准**：商业分发编解码器在部分国家和地区可能需要向专利池取得许可。本仓库的 GPL-3.0 仅涉及著作权，不包含任何专利许可；商业使用前请自行评估。
- **FFmpeg** 以 LGPL / GPL 发布（取决于编译配置）：使用或分发 FFmpeg 动态库时须遵守其许可并保留声明。
- 内置位图字体缓存资源的原始字体许可尚未在仓库内记录，商业发布前请自行核对或替换。
- 本仓库按“现状”提供，不附带任何明示或暗示担保；本节不构成法律意见。

---

## 许可证

GNU General Public License v3.0，详见 [LICENSE](LICENSE)。

---

## 相关项目：Z 系技术体系

本仓库是 Z 系中的纯视觉层，与以下仓库同属一个技术体系（代码上可独立使用）：

- 光栅与渲染全量库：[Z-Raster](https://github.com/PassByYou888/Z-Raster)
- 数据分析与统计：[zAnalysis](https://github.com/PassByYou888/zAnalysis)
- 视频支持库：[Z-H264](https://github.com/PassByYou888/Z-H264)、[Z-H265](https://github.com/PassByYou888/Z-H265)
- 应用框架：[Z-MediaKit](https://github.com/PassByYou888/Z-MediaKit)（zVision 不包含它）
- 构建工具：[Z-PasMake](https://github.com/PassByYou888/Z-PasMake)

---

## 技术体系构成

按项目源码文件归类：

- 渲染与图形体系（S09）
- H.264 视频编解码体系（S13）
- H.265 / HEVC 视频编解码体系（S14）
- FFmpeg 与媒体播放体系（S15）
- 对象数据与存储体系（S02）
- 基础库体系（S01）

---

## 代码量统计

- 代码行（非空、非注释）：688,064 行
- 物理行：868,735 行
- 代码文件：1,636 个
- 语言构成：Pascal 684,406 行（99.5%）；ASM 3,592 行（0.5%）；Shell/Bat/PS 66 行（0.0%）
- 统计口径：代码行为非空且非注释行，不统计二进制、窗体与工程描述文件。

---

## AI 重生成成本假设估算

> 说明：本仓库代码不一定是全部由 AI 生成，很多可能由人工编写；以下仅为“如果本项目全部代码由 AI 从零重新生成”的假设性估算，不代表实际发生费用。价格按 2026 年 12 月 API 标价（1 美元 ≈ 7.1 元人民币）；假设白天工作（不使用 DeepSeek 夜间空闲折扣），按统计学估算，平均每个项目会失败 3 次以上；这里按 3 次失败保守计算（1 次成功 + 3 次失败重试，共 4 次尝试），每轮尝试按源码 token 的输入 5 倍、输出 2 倍计算，不含缓存与 Batch 折扣。
>
> 所有项目都不是凭空造出来的，而是在反反复复的失败、跌倒与重试中不断尝试做出来的，这也是 AI 智能体开发项目的常态。在智能体与 AI 时代普及之前，作者经常推翻自己的设计与架构；每一次推翻都是一次进步，每一次推翻也都是从头再来。大家可以从 ZServer4D，以及从 ZNet 到 ZNetV2 等项目的演进中看到这种蛛丝马迹。

- 源码规模：约 8,506,190 tokens（按 3.34 字符/token 抽样换算）
- 假设 token 消耗：输入约 170,123,800 tokens、输出约 68,049,520 tokens
- DeepSeek（deepseek-v4-pro 白天价）：约 ¥3,368（$474）
- Claude（Claude Sonnet 5.5/5.6）：约 ¥7,247（$1,021）
- GPT（GPT-6.2 Sol）：约 ¥7,247（$1,021）

---

## 完整截图

以下是全部 419 台 demo 的截图，按平台与套件分组排列，每张截图都来自对应演示目录下的 `screenshot.jpg`，配一行说明；每台演示的用途、点击路径与编译方式见 [demo/README.md](demo/README.md) 与各自目录下的 `README.md`。

### Delphi（FMX / VCL） · Render_Demo（99 台）— 渲染引擎与光栅

**`_217_PrimitiveLanguage` — Primitive Language**

![_217_PrimitiveLanguage — Primitive Language](demo/Delphi/Render_Demo/_217_PrimitiveLanguage/screenshot.jpg)

**`_218_Typography` — Typography Under Control**

![_218_Typography — Typography Under Control](demo/Delphi/Render_Demo/_218_Typography/screenshot.jpg)

**`_219_VectorPaths` — Vector Paths**

![_219_VectorPaths — Vector Paths](demo/Delphi/Render_Demo/_219_VectorPaths/screenshot.jpg)

**`_220_RasterTextures` — Procedural Textures**

![_220_RasterTextures — Procedural Textures](demo/Delphi/Render_Demo/_220_RasterTextures/screenshot.jpg)

**`_221_CameraTransform` — Camera and Coordinates**

![_221_CameraTransform — Camera and Coordinates](demo/Delphi/Render_Demo/_221_CameraTransform/screenshot.jpg)

**`_222_ParticleField` — Particle Field**

![_222_ParticleField — Particle Field](demo/Delphi/Render_Demo/_222_ParticleField/screenshot.jpg)

**`_223_AlphaBlend` — Alpha and Blend**

![_223_AlphaBlend — Alpha and Blend](demo/Delphi/Render_Demo/_223_AlphaBlend/screenshot.jpg)

**`_224_DirectComposite` — Direct Composite**

![_224_DirectComposite — Direct Composite](demo/Delphi/Render_Demo/_224_DirectComposite/screenshot.jpg)

**`_225_UIPoster` — UI Poster**

![_225_UIPoster — UI Poster](demo/Delphi/Render_Demo/_225_UIPoster/screenshot.jpg)

**`_226_PlasmaField` — Plasma Field**

![_226_PlasmaField — Plasma Field](demo/Delphi/Render_Demo/_226_PlasmaField/screenshot.jpg)

**`_227_MandelbrotSet` — Mandelbrot Set**

![_227_MandelbrotSet — Mandelbrot Set](demo/Delphi/Render_Demo/_227_MandelbrotSet/screenshot.jpg)

**`_228_Metaballs` — Metaballs**

![_228_Metaballs — Metaballs](demo/Delphi/Render_Demo/_228_Metaballs/screenshot.jpg)

**`_229_BloomGlow` — Bloom and Glow**

![_229_BloomGlow — Bloom and Glow](demo/Delphi/Render_Demo/_229_BloomGlow/screenshot.jpg)

**`_230_Kaleidoscope` — Kaleidoscope**

![_230_Kaleidoscope — Kaleidoscope](demo/Delphi/Render_Demo/_230_Kaleidoscope/screenshot.jpg)

**`_231_VoronoiCells` — Voronoi Cells**

![_231_VoronoiCells — Voronoi Cells](demo/Delphi/Render_Demo/_231_VoronoiCells/screenshot.jpg)

**`_232_Topography` — Topographic Relief**

![_232_Topography — Topographic Relief](demo/Delphi/Render_Demo/_232_Topography/screenshot.jpg)

**`_233_Starfield` — Nebula Starfield**

![_233_Starfield — Nebula Starfield](demo/Delphi/Render_Demo/_233_Starfield/screenshot.jpg)

**`_234_WireframeTorus` — Wireframe Torus**

![_234_WireframeTorus — Wireframe Torus](demo/Delphi/Render_Demo/_234_WireframeTorus/screenshot.jpg)

**`_235_IsometricCity` — Isometric City**

![_235_IsometricCity — Isometric City](demo/Delphi/Render_Demo/_235_IsometricCity/screenshot.jpg)

**`_236_RibbonFlow` — Ribbon Flow**

![_236_RibbonFlow — Ribbon Flow](demo/Delphi/Render_Demo/_236_RibbonFlow/screenshot.jpg)

**`_237_Mandala` — Radial Mandala**

![_237_Mandala — Radial Mandala](demo/Delphi/Render_Demo/_237_Mandala/screenshot.jpg)

**`_238_RaymarchTorus` — Raymarched Torus**

![_238_RaymarchTorus — Raymarched Torus](demo/Delphi/Render_Demo/_238_RaymarchTorus/screenshot.jpg)

**`_239_Tunnel` — Hyperspace Tunnel**

![_239_Tunnel — Hyperspace Tunnel](demo/Delphi/Render_Demo/_239_Tunnel/screenshot.jpg)

**`_240_Smoke` — Smoke Advection**

![_240_Smoke — Smoke Advection](demo/Delphi/Render_Demo/_240_Smoke/screenshot.jpg)

**`_241_Caustics` — Caustic Web**

![_241_Caustics — Caustic Web](demo/Delphi/Render_Demo/_241_Caustics/screenshot.jpg)

**`_242_ShatteredGlass` — Shattered Glass**

![_242_ShatteredGlass — Shattered Glass](demo/Delphi/Render_Demo/_242_ShatteredGlass/screenshot.jpg)

**`_243_VortexParticles` — Vortex Particles**

![_243_VortexParticles — Vortex Particles](demo/Delphi/Render_Demo/_243_VortexParticles/screenshot.jpg)

**`_244_GodRays` — Volumetric Light**

![_244_GodRays — Volumetric Light](demo/Delphi/Render_Demo/_244_GodRays/screenshot.jpg)

**`_245_Marble` — Marble Strata**

![_245_Marble — Marble Strata](demo/Delphi/Render_Demo/_245_Marble/screenshot.jpg)

**`_246_HexMosaic` — Hex Mosaic**

![_246_HexMosaic — Hex Mosaic](demo/Delphi/Render_Demo/_246_HexMosaic/screenshot.jpg)

**`_247_Phyllotaxis` — Phyllotaxis**

![_247_Phyllotaxis — Phyllotaxis](demo/Delphi/Render_Demo/_247_Phyllotaxis/screenshot.jpg)

**`_248_Moire` — Moire Interference**

![_248_Moire — Moire Interference](demo/Delphi/Render_Demo/_248_Moire/screenshot.jpg)

**`_249_NeonHorizon` — Neon Horizon**

![_249_NeonHorizon — Neon Horizon](demo/Delphi/Render_Demo/_249_NeonHorizon/screenshot.jpg)

**`_250_MotionLoom` — Motion Loom**

![_250_MotionLoom — Motion Loom](demo/Delphi/Render_Demo/_250_MotionLoom/screenshot.jpg)

**`_251_BulletBallet` — Bullet Ballet**

![_251_BulletBallet — Bullet Ballet](demo/Delphi/Render_Demo/_251_BulletBallet/screenshot.jpg)

**`_252_SequenceClock` — Sequence Clock**

![_252_SequenceClock — Sequence Clock](demo/Delphi/Render_Demo/_252_SequenceClock/screenshot.jpg)

**`_253_ShadowParade` — Shadow Parade**

![_253_ShadowParade — Shadow Parade](demo/Delphi/Render_Demo/_253_ShadowParade/screenshot.jpg)

**`_254_CameraRig` — Camera Rig**

![_254_CameraRig — Camera Rig](demo/Delphi/Render_Demo/_254_CameraRig/screenshot.jpg)

**`_255_SequenceSwarm` — Sequence Swarm**

![_255_SequenceSwarm — Sequence Swarm](demo/Delphi/Render_Demo/_255_SequenceSwarm/screenshot.jpg)

**`_256_CoordinateSpaces` — Coordinate Spaces**

![_256_CoordinateSpaces — Coordinate Spaces](demo/Delphi/Render_Demo/_256_CoordinateSpaces/screenshot.jpg)

**`_257_TextMatrix` — Text Matrix**

![_257_TextMatrix — Text Matrix](demo/Delphi/Render_Demo/_257_TextMatrix/screenshot.jpg)

**`_258_ContactSheet` — Suite Index**

![_258_ContactSheet — Suite Index](demo/Delphi/Render_Demo/_258_ContactSheet/screenshot.jpg)

**`_259_Geometry2DVectorLab` — Vector and Shape Lab**

![_259_Geometry2DVectorLab — Vector and Shape Lab](demo/Delphi/Render_Demo/_259_Geometry2DVectorLab/screenshot.jpg)

**`_260_Geometry2DPolygonLab` — Polygon and Packing Lab**

![_260_Geometry2DPolygonLab — Polygon and Packing Lab](demo/Delphi/Render_Demo/_260_Geometry2DPolygonLab/screenshot.jpg)

**`_262_LowVectorLab` — Affine Vector and Matrix Lab**

![_262_LowVectorLab — Affine Vector and Matrix Lab](demo/Delphi/Render_Demo/_262_LowVectorLab/screenshot.jpg)

**`_263_RotationLab` — Pitch Turn Roll Lab**

![_263_RotationLab — Pitch Turn Roll Lab](demo/Delphi/Render_Demo/_263_RotationLab/screenshot.jpg)

**`_264_Geometry3DMatrixLab` — Matrix and Box Lab**

![_264_Geometry3DMatrixLab — Matrix and Box Lab](demo/Delphi/Render_Demo/_264_Geometry3DMatrixLab/screenshot.jpg)

**`_266_GeometryIndex` — Geometry Suite Index**

![_266_GeometryIndex — Geometry Suite Index](demo/Delphi/Render_Demo/_266_GeometryIndex/screenshot.jpg)

**`_267_ImageCodecQualityLab` — Image Codec Quality Lab**

![_267_ImageCodecQualityLab — Image Codec Quality Lab](demo/Delphi/Render_Demo/_267_ImageCodecQualityLab/screenshot.jpg)

**`_270_FilterPipelineLab` — Filter Pipeline Lab**

![_270_FilterPipelineLab — Filter Pipeline Lab](demo/Delphi/Render_Demo/_270_FilterPipelineLab/screenshot.jpg)

**`_277_MotionBlockLab` — MOTION BLOCK MASK LAB**

![_277_MotionBlockLab — MOTION BLOCK MASK LAB](demo/Delphi/Render_Demo/_277_MotionBlockLab/screenshot.jpg)

**`_278_MotionCodecLab` — MOTION CODEC LAB**

![_278_MotionCodecLab — MOTION CODEC LAB](demo/Delphi/Render_Demo/_278_MotionCodecLab/screenshot.jpg)

**`_279_MotionFieldLab` — MOTION FIELD LAB**

![_279_MotionFieldLab — MOTION FIELD LAB](demo/Delphi/Render_Demo/_279_MotionFieldLab/screenshot.jpg)

**`_280_MotionTrackLab` — MOTION TRACK LAB**

![_280_MotionTrackLab — MOTION TRACK LAB](demo/Delphi/Render_Demo/_280_MotionTrackLab/screenshot.jpg)

**`_281_MotionStabilizerLab` — MOTION STABILIZER LAB**

![_281_MotionStabilizerLab — MOTION STABILIZER LAB](demo/Delphi/Render_Demo/_281_MotionStabilizerLab/screenshot.jpg)

**`_282_ImageFitLab` — IMAGE FIT LAB**

![_282_ImageFitLab — IMAGE FIT LAB](demo/Delphi/Render_Demo/_282_ImageFitLab/screenshot.jpg)

**`_283_ImageSamplingLab` — IMAGE SAMPLING LAB**

![_283_ImageSamplingLab — IMAGE SAMPLING LAB](demo/Delphi/Render_Demo/_283_ImageSamplingLab/screenshot.jpg)

**`_284_ImageAtlasLab` — IMAGE ATLAS LAB**

![_284_ImageAtlasLab — IMAGE ATLAS LAB](demo/Delphi/Render_Demo/_284_ImageAtlasLab/screenshot.jpg)

**`_285_ImageBlendLab` — IMAGE BLEND LAB**

![_285_ImageBlendLab — IMAGE BLEND LAB](demo/Delphi/Render_Demo/_285_ImageBlendLab/screenshot.jpg)

**`_286_ImageWarpLab` — IMAGE WARP LAB**

![_286_ImageWarpLab — IMAGE WARP LAB](demo/Delphi/Render_Demo/_286_ImageWarpLab/screenshot.jpg)

**`_287_ImageTileLab` — IMAGE TILE LAB**

![_287_ImageTileLab — IMAGE TILE LAB](demo/Delphi/Render_Demo/_287_ImageTileLab/screenshot.jpg)

**`_288_SceneNodeLab` — SCENE NODE LAB**

![_288_SceneNodeLab — SCENE NODE LAB](demo/Delphi/Render_Demo/_288_SceneNodeLab/screenshot.jpg)

**`_289_ImageNodeLab` — IMAGE NODE LAB**

![_289_ImageNodeLab — IMAGE NODE LAB](demo/Delphi/Render_Demo/_289_ImageNodeLab/screenshot.jpg)

**`_290_NodeSwarmLab` — NODE SWARM**

![_290_NodeSwarmLab — NODE SWARM](demo/Delphi/Render_Demo/_290_NodeSwarmLab/screenshot.jpg)

**`_291_TrailChartLab` — TRAIL & SIGNAL**

![_291_TrailChartLab — TRAIL & SIGNAL](demo/Delphi/Render_Demo/_291_TrailChartLab/screenshot.jpg)

**`_292_PairTrailLab` — PAIR TRAILS**

![_292_PairTrailLab — PAIR TRAILS](demo/Delphi/Render_Demo/_292_PairTrailLab/screenshot.jpg)

**`_293_TrailWeightsLab` — TRAIL WEIGHTS**

![_293_TrailWeightsLab — TRAIL WEIGHTS](demo/Delphi/Render_Demo/_293_TrailWeightsLab/screenshot.jpg)

**`_294_SpeedRampLab` — SPEED RAMP**

![_294_SpeedRampLab — SPEED RAMP](demo/Delphi/Render_Demo/_294_SpeedRampLab/screenshot.jpg)

**`_295_PackRaceLab` — PACK RACE**

![_295_PackRaceLab — PACK RACE](demo/Delphi/Render_Demo/_295_PackRaceLab/screenshot.jpg)

**`_296_SideShooterLab` — SIDE SHOOTER**

![_296_SideShooterLab — SIDE SHOOTER](demo/Delphi/Render_Demo/_296_SideShooterLab/screenshot.jpg)

**`_297_AlphaTexGen` — Alpha Texture Generator**

![_297_AlphaTexGen — Alpha Texture Generator](demo/Delphi/Render_Demo/_297_AlphaTexGen/screenshot.jpg)

**`_297_ShadowWallLab` — Alpha Shadow Wall**

![_297_ShadowWallLab — Alpha Shadow Wall](demo/Delphi/Render_Demo/_297_ShadowWallLab/screenshot.jpg)

**`_298_ShadowCacheLab` — SHADOW CACHE FIELD**

![_298_ShadowCacheLab — SHADOW CACHE FIELD](demo/Delphi/Render_Demo/_298_ShadowCacheLab/screenshot.jpg)

**`_299_FlowFieldLab` — CURL FLOW FIELD**

![_299_FlowFieldLab — CURL FLOW FIELD](demo/Delphi/Render_Demo/_299_FlowFieldLab/screenshot.jpg)

**`_300_VoronoiLab` — VORONOI FRACTURE**

![_300_VoronoiLab — VORONOI FRACTURE](demo/Delphi/Render_Demo/_300_VoronoiLab/screenshot.jpg)

**`_301_MetaballLab` — METABALL ISOLINE**

![_301_MetaballLab — METABALL ISOLINE](demo/Delphi/Render_Demo/_301_MetaballLab/screenshot.jpg)

**`_302_SpectrumLab` — SPECTRUM WATERFALL**

![_302_SpectrumLab — SPECTRUM WATERFALL](demo/Delphi/Render_Demo/_302_SpectrumLab/screenshot.jpg)

**`_303_BoidsLab` — BOIDS WITH A HASH**

![_303_BoidsLab — BOIDS WITH A HASH](demo/Delphi/Render_Demo/_303_BoidsLab/screenshot.jpg)

**`_304_RibbonLab` — CATMULL ROM RIBBON**

![_304_RibbonLab — CATMULL ROM RIBBON](demo/Delphi/Render_Demo/_304_RibbonLab/screenshot.jpg)

**`_305_ReactionLab` — GRAY SCOTT FIELDS**

![_305_ReactionLab — GRAY SCOTT FIELDS](demo/Delphi/Render_Demo/_305_ReactionLab/screenshot.jpg)

**`_306_PathLab` — A STAR ON A GRID**

![_306_PathLab — A STAR ON A GRID](demo/Delphi/Render_Demo/_306_PathLab/screenshot.jpg)

**`_307_LSystemLab` — L SYSTEM GARDEN**

![_307_LSystemLab — L SYSTEM GARDEN](demo/Delphi/Render_Demo/_307_LSystemLab/screenshot.jpg)

**`_308_ClothLab` — VERLET CLOTH**

![_308_ClothLab — VERLET CLOTH](demo/Delphi/Render_Demo/_308_ClothLab/screenshot.jpg)

**`_309_TerrainLab` — CONTOUR TERRAIN**

![_309_TerrainLab — CONTOUR TERRAIN](demo/Delphi/Render_Demo/_309_TerrainLab/screenshot.jpg)

**`_310_HullLab` — CONVEX HULL SWEEP**

![_310_HullLab — CONVEX HULL SWEEP](demo/Delphi/Render_Demo/_310_HullLab/screenshot.jpg)

**`_311_WaveLab` — WAVE INTERFERENCE**

![_311_WaveLab — WAVE INTERFERENCE](demo/Delphi/Render_Demo/_311_WaveLab/screenshot.jpg)

**`_312_LifeLab` — LIFE ON A GRID**

![_312_LifeLab — LIFE ON A GRID](demo/Delphi/Render_Demo/_312_LifeLab/screenshot.jpg)

**`_313_CircleLab` — SMALLEST ENCLOSING CIRCLE**

![_313_CircleLab — SMALLEST ENCLOSING CIRCLE](demo/Delphi/Render_Demo/_313_CircleLab/screenshot.jpg)

**`_314_KMeansLab` — K MEANS CLUSTERS**

![_314_KMeansLab — K MEANS CLUSTERS](demo/Delphi/Render_Demo/_314_KMeansLab/screenshot.jpg)

**`_315_SortLab` — SORT RACE**

![_315_SortLab — SORT RACE](demo/Delphi/Render_Demo/_315_SortLab/screenshot.jpg)

**`_316_DelaunayLab` — DELAUNAY MESH**

![_316_DelaunayLab — DELAUNAY MESH](demo/Delphi/Render_Demo/_316_DelaunayLab/screenshot.jpg)

**`_317_HilbertLab` — HILBERT RANGES**

![_317_HilbertLab — HILBERT RANGES](demo/Delphi/Render_Demo/_317_HilbertLab/screenshot.jpg)

**`_318_ContourLab` — MARCHING SQUARES**

![_318_ContourLab — MARCHING SQUARES](demo/Delphi/Render_Demo/_318_ContourLab/screenshot.jpg)

**`_319_RaycastLab` — RAYCAST CORRIDOR**

![_319_RaycastLab — RAYCAST CORRIDOR](demo/Delphi/Render_Demo/_319_RaycastLab/screenshot.jpg)

**`_320_JuliaLab` — JULIA RASTER**

![_320_JuliaLab — JULIA RASTER](demo/Delphi/Render_Demo/_320_JuliaLab/screenshot.jpg)

**`_321_FourierLab` — FOURIER EPICYCLES**

![_321_FourierLab — FOURIER EPICYCLES](demo/Delphi/Render_Demo/_321_FourierLab/screenshot.jpg)

**`_322_Coord3DLab` — 3D COORDINATE LAB**

![_322_Coord3DLab — 3D COORDINATE LAB](demo/Delphi/Render_Demo/_322_Coord3DLab/screenshot.jpg)

**`_323_UIWindowLab` — UI Window Lab**

![_323_UIWindowLab — UI Window Lab](demo/Delphi/Render_Demo/_323_UIWindowLab/screenshot.jpg)

**`_324_UIWidgetLab` — UI Widget Lab**

![_324_UIWidgetLab — UI Widget Lab](demo/Delphi/Render_Demo/_324_UIWidgetLab/screenshot.jpg)


### Delphi（FMX / VCL） · CVTool_Demo（78 台）— 计算机视觉算子

**`_601_CvTool_Overview` — CVTOOL capability board**

![_601_CvTool_Overview — CVTOOL capability board](demo/Delphi/CVTool_Demo/_601_CvTool_Overview/screenshot.jpg)

**`_602_CvTool_GrayThreshold` — Grey, colour and threshold**

![_602_CvTool_GrayThreshold — Grey, colour and threshold](demo/Delphi/CVTool_Demo/_602_CvTool_GrayThreshold/screenshot.jpg)

**`_603_CvTool_Filters` — Denoise filters**

![_603_CvTool_Filters — Denoise filters](demo/Delphi/CVTool_Demo/_603_CvTool_Filters/screenshot.jpg)

**`_604_CvTool_Edges` — Edge operators**

![_604_CvTool_Edges — Edge operators](demo/Delphi/CVTool_Demo/_604_CvTool_Edges/screenshot.jpg)

**`_605_CvTool_Morphology` — Morphology operators**

![_605_CvTool_Morphology — Morphology operators](demo/Delphi/CVTool_Demo/_605_CvTool_Morphology/screenshot.jpg)

**`_606_CvTool_Components` — Components and moments**

![_606_CvTool_Components — Components and moments](demo/Delphi/CVTool_Demo/_606_CvTool_Components/screenshot.jpg)

**`_607_CvTool_Geometry` — Resample and warp**

![_607_CvTool_Geometry — Resample and warp](demo/Delphi/CVTool_Demo/_607_CvTool_Geometry/screenshot.jpg)

**`_608_CvTool_Corners` — Corner detectors**

![_608_CvTool_Corners — Corner detectors](demo/Delphi/CVTool_Demo/_608_CvTool_Corners/screenshot.jpg)

**`_609_CvTool_Matching` — ORB and BRISK matching**

![_609_CvTool_Matching — ORB and BRISK matching](demo/Delphi/CVTool_Demo/_609_CvTool_Matching/screenshot.jpg)

**`_610_CvTool_SiftSurf` — SIFT and SURF**

![_610_CvTool_SiftSurf — SIFT and SURF](demo/Delphi/CVTool_Demo/_610_CvTool_SiftSurf/screenshot.jpg)

**`_611_CvTool_Hough` — Hough circles**

![_611_CvTool_Hough — Hough circles](demo/Delphi/CVTool_Demo/_611_CvTool_Hough/screenshot.jpg)

**`_612_CvTool_TemplateMatch` — Template matching**

![_612_CvTool_TemplateMatch — Template matching](demo/Delphi/CVTool_Demo/_612_CvTool_TemplateMatch/screenshot.jpg)

**`_613_CvTool_Codes` — QR and EAN-13**

![_613_CvTool_Codes — QR and EAN-13](demo/Delphi/CVTool_Demo/_613_CvTool_Codes/screenshot.jpg)

**`_614_CvTool_InpaintClahe` — Inpaint and CLAHE**

![_614_CvTool_InpaintClahe — Inpaint and CLAHE](demo/Delphi/CVTool_Demo/_614_CvTool_InpaintClahe/screenshot.jpg)

**`_615_CvTool_MserBlobHog` — MSER, blobs and HOG**

![_615_CvTool_MserBlobHog — MSER, blobs and HOG](demo/Delphi/CVTool_Demo/_615_CvTool_MserBlobHog/screenshot.jpg)

**`_616_CvTool_Pipeline` — One pipeline, end to end**

![_616_CvTool_Pipeline — One pipeline, end to end](demo/Delphi/CVTool_Demo/_616_CvTool_Pipeline/screenshot.jpg)

**`_617_CvTool_Invariants` — Invariants and exactness**

![_617_CvTool_Invariants — Invariants and exactness](demo/Delphi/CVTool_Demo/_617_CvTool_Invariants/screenshot.jpg)

**`_618_CvTool_Resample` — Resampling: kernels, aliasing, pyramids**

![_618_CvTool_Resample — Resampling: kernels, aliasing, pyramids](demo/Delphi/CVTool_Demo/_618_CvTool_Resample/screenshot.jpg)

**`_619_CvTool_BinaryDesc` — Binary descriptors: Brisk and Orb**

![_619_CvTool_BinaryDesc — Binary descriptors: Brisk and Orb](demo/Delphi/CVTool_Demo/_619_CvTool_BinaryDesc/screenshot.jpg)

**`_620_CvTool_ColorRange` — Colour spaces and range masks**

![_620_CvTool_ColorRange — Colour spaces and range masks](demo/Delphi/CVTool_Demo/_620_CvTool_ColorRange/screenshot.jpg)

**`_621_CvTool_Arithmetic` — Pixel arithmetic, LUT, normalise**

![_621_CvTool_Arithmetic — Pixel arithmetic, LUT, normalise](demo/Delphi/CVTool_Demo/_621_CvTool_Arithmetic/screenshot.jpg)

**`_622_CvTool_Border` — Border extrapolation and polar warp**

![_622_CvTool_Border — Border extrapolation and polar warp](demo/Delphi/CVTool_Demo/_622_CvTool_Border/screenshot.jpg)

**`_623_CvTool_Contours` — Contours, hulls and shape matching**

![_623_CvTool_Contours — Contours, hulls and shape matching](demo/Delphi/CVTool_Demo/_623_CvTool_Contours/screenshot.jpg)

**`_624_CvTool_ShapeFit` — Fitting geometry to contours**

![_624_CvTool_ShapeFit — Fitting geometry to contours](demo/Delphi/CVTool_Demo/_624_CvTool_ShapeFit/screenshot.jpg)

**`_625_CvTool_Histogram` — Histograms, statistics, reductions**

![_625_CvTool_Histogram — Histograms, statistics, reductions](demo/Delphi/CVTool_Demo/_625_CvTool_Histogram/screenshot.jpg)

**`_626_CvTool_Segment` — Flood fill, k-means, watershed, grabcut**

![_626_CvTool_Segment — Flood fill, k-means, watershed, grabcut](demo/Delphi/CVTool_Demo/_626_CvTool_Segment/screenshot.jpg)

**`_627_CvTool_GeometryOps` — Flip, transpose, rotate, concat, subpix**

![_627_CvTool_GeometryOps — Flip, transpose, rotate, concat, subpix](demo/Delphi/CVTool_Demo/_627_CvTool_GeometryOps/screenshot.jpg)

**`_628_CvTool_Filters2D` — Custom kernels, separable, variance, gabor**

![_628_CvTool_Filters2D — Custom kernels, separable, variance, gabor](demo/Delphi/CVTool_Demo/_628_CvTool_Filters2D/screenshot.jpg)

**`_629_CvTool_Motion3D` — Phase correlate, optical flow, homography, projection**

![_629_CvTool_Motion3D — Phase correlate, optical flow, homography, projection](demo/Delphi/CVTool_Demo/_629_CvTool_Motion3D/screenshot.jpg)

**`_630_CvTool_PhotoColor` — Otsu, Hough lines, seamless clone, HLS**

![_630_CvTool_PhotoColor — Otsu, Hough lines, seamless clone, HLS](demo/Delphi/CVTool_Demo/_630_CvTool_PhotoColor/screenshot.jpg)

**`_631_CvTool_ChannelsAlg` — Channels and linear algebra**

![_631_CvTool_ChannelsAlg — Channels and linear algebra](demo/Delphi/CVTool_Demo/_631_CvTool_ChannelsAlg/screenshot.jpg)

**`_632_CvTool_DerivModes` — Derivative kernels, threshold modes, undistortion**

![_632_CvTool_DerivModes — Derivative kernels, threshold modes, undistortion](demo/Delphi/CVTool_Demo/_632_CvTool_DerivModes/screenshot.jpg)

**`_633_CvTool_Pyramid` — Gaussian pyramid, exactly**

![_633_CvTool_Pyramid — Gaussian pyramid, exactly](demo/Delphi/CVTool_Demo/_633_CvTool_Pyramid/screenshot.jpg)

**`_634_CvTool_Clahe` — CLAHE, tile by tile**

![_634_CvTool_Clahe — CLAHE, tile by tile](demo/Delphi/CVTool_Demo/_634_CvTool_Clahe/screenshot.jpg)

**`_635_CvTool_FloodFill` — Flood fill, by the rules**

![_635_CvTool_FloodFill — Flood fill, by the rules](demo/Delphi/CVTool_Demo/_635_CvTool_FloodFill/screenshot.jpg)

**`_636_CvTool_GrabCut` — GrabCut convergence**

![_636_CvTool_GrabCut — GrabCut convergence](demo/Delphi/CVTool_Demo/_636_CvTool_GrabCut/screenshot.jpg)

**`_637_CvTool_Bilateral` — Bilateral, knob by knob**

![_637_CvTool_Bilateral — Bilateral, knob by knob](demo/Delphi/CVTool_Demo/_637_CvTool_Bilateral/screenshot.jpg)

**`_638_CvTool_HoughGrid` — Hough accumulator resolution**

![_638_CvTool_HoughGrid — Hough accumulator resolution](demo/Delphi/CVTool_Demo/_638_CvTool_HoughGrid/screenshot.jpg)

**`_639_CvTool_CannyParams` — Canny: aperture, hysteresis, L1 or L2**

![_639_CvTool_CannyParams — Canny: aperture, hysteresis, L1 or L2](demo/Delphi/CVTool_Demo/_639_CvTool_CannyParams/screenshot.jpg)

**`_640_CvTool_KMeans` — K-means quantization: how many levels?**

![_640_CvTool_KMeans — K-means quantization: how many levels?](demo/Delphi/CVTool_Demo/_640_CvTool_KMeans/screenshot.jpg)

**`_641_CvTool_Watershed` — Watershed: markers decide the basins**

![_641_CvTool_Watershed — Watershed: markers decide the basins](demo/Delphi/CVTool_Demo/_641_CvTool_Watershed/screenshot.jpg)

**`_642_CvTool_HuMatch` — Hu moments: rotate, scale, match**

![_642_CvTool_HuMatch — Hu moments: rotate, scale, match](demo/Delphi/CVTool_Demo/_642_CvTool_HuMatch/screenshot.jpg)

**`_643_CvTool_Surf` — SURF: threshold, octaves and invariance**

![_643_CvTool_Surf — SURF: threshold, octaves and invariance](demo/Delphi/CVTool_Demo/_643_CvTool_Surf/screenshot.jpg)

**`_644_CvTool_Inpaint` — Inpaint: radius, hole width and method**

![_644_CvTool_Inpaint — Inpaint: radius, hole width and method](demo/Delphi/CVTool_Demo/_644_CvTool_Inpaint/screenshot.jpg)

**`_645_CvTool_QrRobust` — QR: blur, scale, quiet zone, noise**

![_645_CvTool_QrRobust — QR: blur, scale, quiet zone, noise](demo/Delphi/CVTool_Demo/_645_CvTool_QrRobust/screenshot.jpg)

**`_646_CvTool_BarcodeWalls` — Barcode: module width, rows, blur, tilt**

![_646_CvTool_BarcodeWalls — Barcode: module width, rows, blur, tilt](demo/Delphi/CVTool_Demo/_646_CvTool_BarcodeWalls/screenshot.jpg)

**`_647_CvTool_HogGrid` — HOG: cell, block stride, bins**

![_647_CvTool_HogGrid — HOG: cell, block stride, bins](demo/Delphi/CVTool_Demo/_647_CvTool_HogGrid/screenshot.jpg)

**`_648_CvTool_FlowParams` — Optical flow: window, levels, threshold**

![_648_CvTool_FlowParams — Optical flow: window, levels, threshold](demo/Delphi/CVTool_Demo/_648_CvTool_FlowParams/screenshot.jpg)

**`_649_CvTool_ThresholdModes` — Threshold: level, auto, polarity**

![_649_CvTool_ThresholdModes — Threshold: level, auto, polarity](demo/Delphi/CVTool_Demo/_649_CvTool_ThresholdModes/screenshot.jpg)

**`_650_CvTool_MorphShapes` — Morphology: shape, size, iteration**

![_650_CvTool_MorphShapes — Morphology: shape, size, iteration](demo/Delphi/CVTool_Demo/_650_CvTool_MorphShapes/screenshot.jpg)

**`_651_CvTool_ComponentLabels` — Components: connectivity, area, stats**

![_651_CvTool_ComponentLabels — Components: connectivity, area, stats](demo/Delphi/CVTool_Demo/_651_CvTool_ComponentLabels/screenshot.jpg)

**`_652_CvTool_HoughBins` — Hough: rho step, theta step, votes**

![_652_CvTool_HoughBins — Hough: rho step, theta step, votes](demo/Delphi/CVTool_Demo/_652_CvTool_HoughBins/screenshot.jpg)

**`_653_CvTool_ResizeMethods` — Resize: nearest, linear, area, cubic**

![_653_CvTool_ResizeMethods — Resize: nearest, linear, area, cubic](demo/Delphi/CVTool_Demo/_653_CvTool_ResizeMethods/screenshot.jpg)

**`_654_CvTool_BlurKernels` — Blur: box, gaussian, median, bilateral**

![_654_CvTool_BlurKernels — Blur: box, gaussian, median, bilateral](demo/Delphi/CVTool_Demo/_654_CvTool_BlurKernels/screenshot.jpg)

**`_655_CvTool_RemapWarp` — Remap vs warpAffine**

![_655_CvTool_RemapWarp — Remap vs warpAffine](demo/Delphi/CVTool_Demo/_655_CvTool_RemapWarp/screenshot.jpg)

**`_656_CvTool_DistanceFields` — Distance: L1, L2 and chamfer**

![_656_CvTool_DistanceFields — Distance: L1, L2 and chamfer](demo/Delphi/CVTool_Demo/_656_CvTool_DistanceFields/screenshot.jpg)

**`_657_CvTool_ChannelPlanes` — Channels: split, merge, alpha**

![_657_CvTool_ChannelPlanes — Channels: split, merge, alpha](demo/Delphi/CVTool_Demo/_657_CvTool_ChannelPlanes/screenshot.jpg)

**`_658_CvTool_AffineFit` — Affine and perspective fit**

![_658_CvTool_AffineFit — Affine and perspective fit](demo/Delphi/CVTool_Demo/_658_CvTool_AffineFit/screenshot.jpg)

**`_659_CvTool_FilterExtra` — Separable, squared box, Gabor**

![_659_CvTool_FilterExtra — Separable, squared box, Gabor](demo/Delphi/CVTool_Demo/_659_CvTool_FilterExtra/screenshot.jpg)

**`_660_CvTool_PolarShift` — Polar: rotation becomes a shift**

![_660_CvTool_PolarShift — Polar: rotation becomes a shift](demo/Delphi/CVTool_Demo/_660_CvTool_PolarShift/screenshot.jpg)

**`_661_CvTool_Accumulators` — Accumulate, reduce, sort**

![_661_CvTool_Accumulators — Accumulate, reduce, sort](demo/Delphi/CVTool_Demo/_661_CvTool_Accumulators/screenshot.jpg)

**`_662_CvTool_ShapeMetric` — MatchShapes: what it ignores**

![_662_CvTool_ShapeMetric — MatchShapes: what it ignores](demo/Delphi/CVTool_Demo/_662_CvTool_ShapeMetric/screenshot.jpg)

**`_663_CvTool_GreyMorph` — Grey morphology: the probe wins**

![_663_CvTool_GreyMorph — Grey morphology: the probe wins](demo/Delphi/CVTool_Demo/_663_CvTool_GreyMorph/screenshot.jpg)

**`_664_CvTool_ColorSpaces` — Colour spaces: HSV, HLS, back**

![_664_CvTool_ColorSpaces — Colour spaces: HSV, HLS, back](demo/Delphi/CVTool_Demo/_664_CvTool_ColorSpaces/screenshot.jpg)

**`_665_CvTool_PyramidRecon` — Pyramids: what Laplacian puts back**

![_665_CvTool_PyramidRecon — Pyramids: what Laplacian puts back](demo/Delphi/CVTool_Demo/_665_CvTool_PyramidRecon/screenshot.jpg)

**`_666_CvTool_MomentOrientation` — Moments: which way the blob points**

![_666_CvTool_MomentOrientation — Moments: which way the blob points](demo/Delphi/CVTool_Demo/_666_CvTool_MomentOrientation/screenshot.jpg)

**`_667_CvTool_TransformAlgebra` — Affine algebra: order, pivot, inverse**

![_667_CvTool_TransformAlgebra — Affine algebra: order, pivot, inverse](demo/Delphi/CVTool_Demo/_667_CvTool_TransformAlgebra/screenshot.jpg)

**`_668_CvTool_StatsNorms` — Statistics: norms, ties, 64 bit sums**

![_668_CvTool_StatsNorms — Statistics: norms, ties, 64 bit sums](demo/Delphi/CVTool_Demo/_668_CvTool_StatsNorms/screenshot.jpg)

**`_669_CvTool_NormalizeModes` — Normalize: Alpha, Beta and four norms**

![_669_CvTool_NormalizeModes — Normalize: Alpha, Beta and four norms](demo/Delphi/CVTool_Demo/_669_CvTool_NormalizeModes/screenshot.jpg)

**`_670_CvTool_BlobFilters` — Blobs: threshold, area, circularity**

![_670_CvTool_BlobFilters — Blobs: threshold, area, circularity](demo/Delphi/CVTool_Demo/_670_CvTool_BlobFilters/screenshot.jpg)

**`_671_CvTool_MserScale` — MSER: delta, variation, both polarities**

![_671_CvTool_MserScale — MSER: delta, variation, both polarities](demo/Delphi/CVTool_Demo/_671_CvTool_MserScale/screenshot.jpg)

**`_672_CvTool_TemplateAlgebra` — Template match: six methods, one peak**

![_672_CvTool_TemplateAlgebra — Template match: six methods, one peak](demo/Delphi/CVTool_Demo/_672_CvTool_TemplateAlgebra/screenshot.jpg)

**`_673_CvTool_SvdRank` — PCA and SVD: rank, energy, conditioning**

![_673_CvTool_SvdRank — PCA and SVD: rank, energy, conditioning](demo/Delphi/CVTool_Demo/_673_CvTool_SvdRank/screenshot.jpg)

**`_674_CvTool_HomographyFit` — Homography: four points, outliers, degenerate sets**

![_674_CvTool_HomographyFit — Homography: four points, outliers, degenerate sets](demo/Delphi/CVTool_Demo/_674_CvTool_HomographyFit/screenshot.jpg)

**`_675_CvTool_CameraModel` — Camera model: Rodrigues, project, undistort**

![_675_CvTool_CameraModel — Camera model: Rodrigues, project, undistort](demo/Delphi/CVTool_Demo/_675_CvTool_CameraModel/screenshot.jpg)

**`_676_CvTool_SiftScale` — SIFT: scale, orientation, descriptor**

![_676_CvTool_SiftScale — SIFT: scale, orientation, descriptor](demo/Delphi/CVTool_Demo/_676_CvTool_SiftScale/screenshot.jpg)

**`_677_CvTool_FastArc` — FAST: the arc, the gate, the suppression**

![_677_CvTool_FastArc — FAST: the arc, the gate, the suppression](demo/Delphi/CVTool_Demo/_677_CvTool_FastArc/screenshot.jpg)

**`_678_CvTool_FlipAxis` — Flip and transpose: mirrors, axes, handedness**

![_678_CvTool_FlipAxis — Flip and transpose: mirrors, axes, handedness](demo/Delphi/CVTool_Demo/_678_CvTool_FlipAxis/screenshot.jpg)


### Delphi（FMX / VCL） · Chart_Demo（17 台）— 图表族

**`_280_Chart_Overview` — Overview**

![_280_Chart_Overview — Overview](demo/Delphi/Chart_Demo/_280_Chart_Overview/screenshot.jpg)

**`_281_Chart_Trends` — Trends, gaps and stacking**

![_281_Chart_Trends — Trends, gaps and stacking](demo/Delphi/Chart_Demo/_281_Chart_Trends/screenshot.jpg)

**`_282_Chart_Distribution` — Distribution and uncertainty**

![_282_Chart_Distribution — Distribution and uncertainty](demo/Delphi/Chart_Demo/_282_Chart_Distribution/screenshot.jpg)

**`_283_Chart_Classifier` — Classifier evidence**

![_283_Chart_Classifier — Classifier evidence](demo/Delphi/Chart_Demo/_283_Chart_Classifier/screenshot.jpg)

**`_284_Chart_Financial` — Financial views**

![_284_Chart_Financial — Financial views](demo/Delphi/Chart_Demo/_284_Chart_Financial/screenshot.jpg)

**`_285_Chart_Dashboard` — Eleven small multiples**

![_285_Chart_Dashboard — Eleven small multiples](demo/Delphi/Chart_Demo/_285_Chart_Dashboard/screenshot.jpg)

**`_286_Chart_ThemeLab` — Chart theme laboratory**

![_286_Chart_ThemeLab — Chart theme laboratory](demo/Delphi/Chart_Demo/_286_Chart_ThemeLab/screenshot.jpg)

**`_287_Chart_StressLab` — Dense data stress lab**

![_287_Chart_StressLab — Dense data stress lab](demo/Delphi/Chart_Demo/_287_Chart_StressLab/screenshot.jpg)

**`_288_Chart_AnalyticsLab` — Analytics workbench**

![_288_Chart_AnalyticsLab — Analytics workbench](demo/Delphi/Chart_Demo/_288_Chart_AnalyticsLab/screenshot.jpg)

**`_289_Chart_Solid3D` — Solid 3D gallery**

![_289_Chart_Solid3D — Solid 3D gallery](demo/Delphi/Chart_Demo/_289_Chart_Solid3D/screenshot.jpg)

**`_290_Chart_Depth3D` — Depth 3D gallery**

![_290_Chart_Depth3D — Depth 3D gallery](demo/Delphi/Chart_Demo/_290_Chart_Depth3D/screenshot.jpg)

**`_291_Chart_Effects2D` — 2D effect gallery**

![_291_Chart_Effects2D — 2D effect gallery](demo/Delphi/Chart_Demo/_291_Chart_Effects2D/screenshot.jpg)

**`_292_Chart_Effects3D` — 3D effect gallery**

![_292_Chart_Effects3D — 3D effect gallery](demo/Delphi/Chart_Demo/_292_Chart_Effects3D/screenshot.jpg)

**`_293_Chart_Effects2D_More` — 2D effect gallery II**

![_293_Chart_Effects2D_More — 2D effect gallery II](demo/Delphi/Chart_Demo/_293_Chart_Effects2D_More/screenshot.jpg)

**`_294_Chart_Effects2D_Flow` — 2D effect gallery III**

![_294_Chart_Effects2D_Flow — 2D effect gallery III](demo/Delphi/Chart_Demo/_294_Chart_Effects2D_Flow/screenshot.jpg)

**`_295_Chart_Effects3D_More` — 3D effect gallery II**

![_295_Chart_Effects3D_More — 3D effect gallery II](demo/Delphi/Chart_Demo/_295_Chart_Effects3D_More/screenshot.jpg)

**`_296_ScriptChart_Overview` — ScriptChart overview**

![_296_ScriptChart_Overview — ScriptChart overview](demo/Delphi/Chart_Demo/_296_ScriptChart_Overview/screenshot.jpg)


### Delphi（FMX / VCL） · FFMPEG_Demo（5 台）— FFmpeg 编解码与推拉流

**`_900_FFmpegVsPascalCodec` — FFmpeg vs Pascal codec compare lab**

![_900_FFmpegVsPascalCodec — FFmpeg vs Pascal codec compare lab](demo/Delphi/FFMPEG_Demo/_900_FFmpegVsPascalCodec/screenshot.jpg)

**`_901_VclRenderEncodeLab` — VCL render + encode lab**

![_901_VclRenderEncodeLab — VCL render + encode lab](demo/Delphi/FFMPEG_Demo/_901_VclRenderEncodeLab/screenshot.jpg)

**`_902_DecodePlaybackLab` — Decode playback lab**

![_902_DecodePlaybackLab — Decode playback lab](demo/Delphi/FFMPEG_Demo/_902_DecodePlaybackLab/screenshot.jpg)

**`_903_SeekIndexLab` — Seek index lab**

![_903_SeekIndexLab — Seek index lab](demo/Delphi/FFMPEG_Demo/_903_SeekIndexLab/screenshot.jpg)

**`_904_SeekIndexFMX` — Seek index FMX scene**

![_904_SeekIndexFMX — Seek index FMX scene](demo/Delphi/FFMPEG_Demo/_904_SeekIndexFMX/screenshot.jpg)


### Lazarus（LCL） · Render_Demo（110 台）— 渲染引擎与光栅

**`_217_PrimitiveLanguage` — Primitive Language**

![_217_PrimitiveLanguage — Primitive Language](demo/Lazarus/Render_Demo/_217_PrimitiveLanguage/screenshot.jpg)

**`_218_Typography` — Typography Under Control**

![_218_Typography — Typography Under Control](demo/Lazarus/Render_Demo/_218_Typography/screenshot.jpg)

**`_219_VectorPaths` — Vector Paths**

![_219_VectorPaths — Vector Paths](demo/Lazarus/Render_Demo/_219_VectorPaths/screenshot.jpg)

**`_220_RasterTextures` — Procedural Textures**

![_220_RasterTextures — Procedural Textures](demo/Lazarus/Render_Demo/_220_RasterTextures/screenshot.jpg)

**`_221_CameraTransform` — Camera and Coordinates**

![_221_CameraTransform — Camera and Coordinates](demo/Lazarus/Render_Demo/_221_CameraTransform/screenshot.jpg)

**`_222_ParticleField` — Particle Field**

![_222_ParticleField — Particle Field](demo/Lazarus/Render_Demo/_222_ParticleField/screenshot.jpg)

**`_223_AlphaBlend` — Alpha and Blend**

![_223_AlphaBlend — Alpha and Blend](demo/Lazarus/Render_Demo/_223_AlphaBlend/screenshot.jpg)

**`_224_DirectComposite` — Direct Composite**

![_224_DirectComposite — Direct Composite](demo/Lazarus/Render_Demo/_224_DirectComposite/screenshot.jpg)

**`_225_UIPoster` — UI Poster**

![_225_UIPoster — UI Poster](demo/Lazarus/Render_Demo/_225_UIPoster/screenshot.jpg)

**`_226_PlasmaField` — Plasma Field**

![_226_PlasmaField — Plasma Field](demo/Lazarus/Render_Demo/_226_PlasmaField/screenshot.jpg)

**`_227_MandelbrotSet` — Mandelbrot Set**

![_227_MandelbrotSet — Mandelbrot Set](demo/Lazarus/Render_Demo/_227_MandelbrotSet/screenshot.jpg)

**`_228_Metaballs` — Metaballs**

![_228_Metaballs — Metaballs](demo/Lazarus/Render_Demo/_228_Metaballs/screenshot.jpg)

**`_229_BloomGlow` — Bloom and Glow**

![_229_BloomGlow — Bloom and Glow](demo/Lazarus/Render_Demo/_229_BloomGlow/screenshot.jpg)

**`_230_Kaleidoscope` — Kaleidoscope**

![_230_Kaleidoscope — Kaleidoscope](demo/Lazarus/Render_Demo/_230_Kaleidoscope/screenshot.jpg)

**`_231_VoronoiCells` — Voronoi Cells**

![_231_VoronoiCells — Voronoi Cells](demo/Lazarus/Render_Demo/_231_VoronoiCells/screenshot.jpg)

**`_232_Topography` — Topographic Relief**

![_232_Topography — Topographic Relief](demo/Lazarus/Render_Demo/_232_Topography/screenshot.jpg)

**`_233_Starfield` — Nebula Starfield**

![_233_Starfield — Nebula Starfield](demo/Lazarus/Render_Demo/_233_Starfield/screenshot.jpg)

**`_234_WireframeTorus` — Wireframe Torus**

![_234_WireframeTorus — Wireframe Torus](demo/Lazarus/Render_Demo/_234_WireframeTorus/screenshot.jpg)

**`_235_IsometricCity` — Isometric City**

![_235_IsometricCity — Isometric City](demo/Lazarus/Render_Demo/_235_IsometricCity/screenshot.jpg)

**`_236_RibbonFlow` — Ribbon Flow**

![_236_RibbonFlow — Ribbon Flow](demo/Lazarus/Render_Demo/_236_RibbonFlow/screenshot.jpg)

**`_237_Mandala` — Radial Mandala**

![_237_Mandala — Radial Mandala](demo/Lazarus/Render_Demo/_237_Mandala/screenshot.jpg)

**`_238_RaymarchTorus` — Raymarched Torus**

![_238_RaymarchTorus — Raymarched Torus](demo/Lazarus/Render_Demo/_238_RaymarchTorus/screenshot.jpg)

**`_239_Tunnel` — Hyperspace Tunnel**

![_239_Tunnel — Hyperspace Tunnel](demo/Lazarus/Render_Demo/_239_Tunnel/screenshot.jpg)

**`_240_Smoke` — Smoke Advection**

![_240_Smoke — Smoke Advection](demo/Lazarus/Render_Demo/_240_Smoke/screenshot.jpg)

**`_241_Caustics` — Caustic Web**

![_241_Caustics — Caustic Web](demo/Lazarus/Render_Demo/_241_Caustics/screenshot.jpg)

**`_242_ShatteredGlass` — Shattered Glass**

![_242_ShatteredGlass — Shattered Glass](demo/Lazarus/Render_Demo/_242_ShatteredGlass/screenshot.jpg)

**`_243_VortexParticles` — Vortex Particles**

![_243_VortexParticles — Vortex Particles](demo/Lazarus/Render_Demo/_243_VortexParticles/screenshot.jpg)

**`_244_GodRays` — Volumetric Light**

![_244_GodRays — Volumetric Light](demo/Lazarus/Render_Demo/_244_GodRays/screenshot.jpg)

**`_245_Marble` — Marble Strata**

![_245_Marble — Marble Strata](demo/Lazarus/Render_Demo/_245_Marble/screenshot.jpg)

**`_246_HexMosaic` — Hex Mosaic**

![_246_HexMosaic — Hex Mosaic](demo/Lazarus/Render_Demo/_246_HexMosaic/screenshot.jpg)

**`_247_Phyllotaxis` — Phyllotaxis**

![_247_Phyllotaxis — Phyllotaxis](demo/Lazarus/Render_Demo/_247_Phyllotaxis/screenshot.jpg)

**`_248_Moire` — Moire Interference**

![_248_Moire — Moire Interference](demo/Lazarus/Render_Demo/_248_Moire/screenshot.jpg)

**`_249_NeonHorizon` — Neon Horizon**

![_249_NeonHorizon — Neon Horizon](demo/Lazarus/Render_Demo/_249_NeonHorizon/screenshot.jpg)

**`_250_MotionLoom` — Motion Loom**

![_250_MotionLoom — Motion Loom](demo/Lazarus/Render_Demo/_250_MotionLoom/screenshot.jpg)

**`_251_BulletBallet` — Bullet Ballet**

![_251_BulletBallet — Bullet Ballet](demo/Lazarus/Render_Demo/_251_BulletBallet/screenshot.jpg)

**`_252_SequenceClock` — Sequence Clock**

![_252_SequenceClock — Sequence Clock](demo/Lazarus/Render_Demo/_252_SequenceClock/screenshot.jpg)

**`_253_ShadowParade` — Shadow Parade**

![_253_ShadowParade — Shadow Parade](demo/Lazarus/Render_Demo/_253_ShadowParade/screenshot.jpg)

**`_254_CameraRig` — Camera Rig**

![_254_CameraRig — Camera Rig](demo/Lazarus/Render_Demo/_254_CameraRig/screenshot.jpg)

**`_255_SequenceSwarm` — Sequence Swarm**

![_255_SequenceSwarm — Sequence Swarm](demo/Lazarus/Render_Demo/_255_SequenceSwarm/screenshot.jpg)

**`_256_CoordinateSpaces` — Coordinate Spaces**

![_256_CoordinateSpaces — Coordinate Spaces](demo/Lazarus/Render_Demo/_256_CoordinateSpaces/screenshot.jpg)

**`_257_TextMatrix` — Text Matrix**

![_257_TextMatrix — Text Matrix](demo/Lazarus/Render_Demo/_257_TextMatrix/screenshot.jpg)

**`_258_ContactSheet` — Suite Index**

![_258_ContactSheet — Suite Index](demo/Lazarus/Render_Demo/_258_ContactSheet/screenshot.jpg)

**`_259_Geometry2DVectorLab` — Vector and Shape Lab**

![_259_Geometry2DVectorLab — Vector and Shape Lab](demo/Lazarus/Render_Demo/_259_Geometry2DVectorLab/screenshot.jpg)

**`_260_Geometry2DPolygonLab` — Polygon and Packing Lab**

![_260_Geometry2DPolygonLab — Polygon and Packing Lab](demo/Lazarus/Render_Demo/_260_Geometry2DPolygonLab/screenshot.jpg)

**`_262_LowVectorLab` — Affine Vector and Matrix Lab**

![_262_LowVectorLab — Affine Vector and Matrix Lab](demo/Lazarus/Render_Demo/_262_LowVectorLab/screenshot.jpg)

**`_263_RotationLab` — Pitch Turn Roll Lab**

![_263_RotationLab — Pitch Turn Roll Lab](demo/Lazarus/Render_Demo/_263_RotationLab/screenshot.jpg)

**`_264_Geometry3DMatrixLab` — Matrix and Box Lab**

![_264_Geometry3DMatrixLab — Matrix and Box Lab](demo/Lazarus/Render_Demo/_264_Geometry3DMatrixLab/screenshot.jpg)

**`_266_GeometryIndex` — Geometry Suite Index**

![_266_GeometryIndex — Geometry Suite Index](demo/Lazarus/Render_Demo/_266_GeometryIndex/screenshot.jpg)

**`_267_ImageCodecQualityLab` — Image Codec Quality Lab**

![_267_ImageCodecQualityLab — Image Codec Quality Lab](demo/Lazarus/Render_Demo/_267_ImageCodecQualityLab/screenshot.jpg)

**`_270_FilterPipelineLab` — Filter Pipeline Lab**

![_270_FilterPipelineLab — Filter Pipeline Lab](demo/Lazarus/Render_Demo/_270_FilterPipelineLab/screenshot.jpg)

**`_277_MotionBlockLab` — MOTION BLOCK MASK LAB**

![_277_MotionBlockLab — MOTION BLOCK MASK LAB](demo/Lazarus/Render_Demo/_277_MotionBlockLab/screenshot.jpg)

**`_278_MotionCodecLab` — MOTION CODEC LAB**

![_278_MotionCodecLab — MOTION CODEC LAB](demo/Lazarus/Render_Demo/_278_MotionCodecLab/screenshot.jpg)

**`_279_MotionFieldLab` — MOTION FIELD LAB**

![_279_MotionFieldLab — MOTION FIELD LAB](demo/Lazarus/Render_Demo/_279_MotionFieldLab/screenshot.jpg)

**`_280_MotionTrackLab` — MOTION TRACK LAB**

![_280_MotionTrackLab — MOTION TRACK LAB](demo/Lazarus/Render_Demo/_280_MotionTrackLab/screenshot.jpg)

**`_281_MotionStabilizerLab` — MOTION STABILIZER LAB**

![_281_MotionStabilizerLab — MOTION STABILIZER LAB](demo/Lazarus/Render_Demo/_281_MotionStabilizerLab/screenshot.jpg)

**`_282_ImageFitLab` — IMAGE FIT LAB**

![_282_ImageFitLab — IMAGE FIT LAB](demo/Lazarus/Render_Demo/_282_ImageFitLab/screenshot.jpg)

**`_283_ImageSamplingLab` — IMAGE SAMPLING LAB**

![_283_ImageSamplingLab — IMAGE SAMPLING LAB](demo/Lazarus/Render_Demo/_283_ImageSamplingLab/screenshot.jpg)

**`_284_ImageAtlasLab` — IMAGE ATLAS LAB**

![_284_ImageAtlasLab — IMAGE ATLAS LAB](demo/Lazarus/Render_Demo/_284_ImageAtlasLab/screenshot.jpg)

**`_285_ImageBlendLab` — IMAGE BLEND LAB**

![_285_ImageBlendLab — IMAGE BLEND LAB](demo/Lazarus/Render_Demo/_285_ImageBlendLab/screenshot.jpg)

**`_286_ImageWarpLab` — IMAGE WARP LAB**

![_286_ImageWarpLab — IMAGE WARP LAB](demo/Lazarus/Render_Demo/_286_ImageWarpLab/screenshot.jpg)

**`_287_ImageTileLab` — IMAGE TILE LAB**

![_287_ImageTileLab — IMAGE TILE LAB](demo/Lazarus/Render_Demo/_287_ImageTileLab/screenshot.jpg)

**`_288_SceneNodeLab` — SCENE NODE LAB**

![_288_SceneNodeLab — SCENE NODE LAB](demo/Lazarus/Render_Demo/_288_SceneNodeLab/screenshot.jpg)

**`_289_ImageNodeLab` — IMAGE NODE LAB**

![_289_ImageNodeLab — IMAGE NODE LAB](demo/Lazarus/Render_Demo/_289_ImageNodeLab/screenshot.jpg)

**`_290_NodeSwarmLab` — NODE SWARM**

![_290_NodeSwarmLab — NODE SWARM](demo/Lazarus/Render_Demo/_290_NodeSwarmLab/screenshot.jpg)

**`_291_TrailChartLab` — TRAIL & SIGNAL**

![_291_TrailChartLab — TRAIL & SIGNAL](demo/Lazarus/Render_Demo/_291_TrailChartLab/screenshot.jpg)

**`_292_PairTrailLab` — PAIR TRAILS**

![_292_PairTrailLab — PAIR TRAILS](demo/Lazarus/Render_Demo/_292_PairTrailLab/screenshot.jpg)

**`_293_TrailWeightsLab` — TRAIL WEIGHTS**

![_293_TrailWeightsLab — TRAIL WEIGHTS](demo/Lazarus/Render_Demo/_293_TrailWeightsLab/screenshot.jpg)

**`_294_SpeedRampLab` — SPEED RAMP**

![_294_SpeedRampLab — SPEED RAMP](demo/Lazarus/Render_Demo/_294_SpeedRampLab/screenshot.jpg)

**`_295_PackRaceLab` — PACK RACE**

![_295_PackRaceLab — PACK RACE](demo/Lazarus/Render_Demo/_295_PackRaceLab/screenshot.jpg)

**`_296_SideShooterLab` — SIDE SHOOTER**

![_296_SideShooterLab — SIDE SHOOTER](demo/Lazarus/Render_Demo/_296_SideShooterLab/screenshot.jpg)

**`_297_AlphaTexGen` — Alpha Texture Generator**

![_297_AlphaTexGen — Alpha Texture Generator](demo/Lazarus/Render_Demo/_297_AlphaTexGen/screenshot.jpg)

**`_298_ShadowCacheLab` — SHADOW CACHE FIELD**

![_298_ShadowCacheLab — SHADOW CACHE FIELD](demo/Lazarus/Render_Demo/_298_ShadowCacheLab/screenshot.jpg)

**`_299_FlowFieldLab` — CURL FLOW FIELD**

![_299_FlowFieldLab — CURL FLOW FIELD](demo/Lazarus/Render_Demo/_299_FlowFieldLab/screenshot.jpg)

**`_300_VoronoiLab` — VORONOI FRACTURE**

![_300_VoronoiLab — VORONOI FRACTURE](demo/Lazarus/Render_Demo/_300_VoronoiLab/screenshot.jpg)

**`_301_MetaballLab` — METABALL ISOLINE**

![_301_MetaballLab — METABALL ISOLINE](demo/Lazarus/Render_Demo/_301_MetaballLab/screenshot.jpg)

**`_302_SpectrumLab` — SPECTRUM WATERFALL**

![_302_SpectrumLab — SPECTRUM WATERFALL](demo/Lazarus/Render_Demo/_302_SpectrumLab/screenshot.jpg)

**`_303_BoidsLab` — BOIDS WITH A HASH**

![_303_BoidsLab — BOIDS WITH A HASH](demo/Lazarus/Render_Demo/_303_BoidsLab/screenshot.jpg)

**`_304_RibbonLab` — CATMULL ROM RIBBON**

![_304_RibbonLab — CATMULL ROM RIBBON](demo/Lazarus/Render_Demo/_304_RibbonLab/screenshot.jpg)

**`_305_ReactionLab` — GRAY SCOTT FIELDS**

![_305_ReactionLab — GRAY SCOTT FIELDS](demo/Lazarus/Render_Demo/_305_ReactionLab/screenshot.jpg)

**`_306_PathLab` — A STAR ON A GRID**

![_306_PathLab — A STAR ON A GRID](demo/Lazarus/Render_Demo/_306_PathLab/screenshot.jpg)

**`_307_LSystemLab` — L SYSTEM GARDEN**

![_307_LSystemLab — L SYSTEM GARDEN](demo/Lazarus/Render_Demo/_307_LSystemLab/screenshot.jpg)

**`_308_ClothLab` — VERLET CLOTH**

![_308_ClothLab — VERLET CLOTH](demo/Lazarus/Render_Demo/_308_ClothLab/screenshot.jpg)

**`_309_TerrainLab` — CONTOUR TERRAIN**

![_309_TerrainLab — CONTOUR TERRAIN](demo/Lazarus/Render_Demo/_309_TerrainLab/screenshot.jpg)

**`_310_HullLab` — CONVEX HULL SWEEP**

![_310_HullLab — CONVEX HULL SWEEP](demo/Lazarus/Render_Demo/_310_HullLab/screenshot.jpg)

**`_311_WaveLab` — WAVE INTERFERENCE**

![_311_WaveLab — WAVE INTERFERENCE](demo/Lazarus/Render_Demo/_311_WaveLab/screenshot.jpg)

**`_312_LifeLab` — LIFE ON A GRID**

![_312_LifeLab — LIFE ON A GRID](demo/Lazarus/Render_Demo/_312_LifeLab/screenshot.jpg)

**`_313_CircleLab` — SMALLEST ENCLOSING CIRCLE**

![_313_CircleLab — SMALLEST ENCLOSING CIRCLE](demo/Lazarus/Render_Demo/_313_CircleLab/screenshot.jpg)

**`_314_KMeansLab` — K MEANS CLUSTERS**

![_314_KMeansLab — K MEANS CLUSTERS](demo/Lazarus/Render_Demo/_314_KMeansLab/screenshot.jpg)

**`_315_SortLab` — SORT RACE**

![_315_SortLab — SORT RACE](demo/Lazarus/Render_Demo/_315_SortLab/screenshot.jpg)

**`_316_DelaunayLab` — DELAUNAY MESH**

![_316_DelaunayLab — DELAUNAY MESH](demo/Lazarus/Render_Demo/_316_DelaunayLab/screenshot.jpg)

**`_317_HilbertLab` — HILBERT RANGES**

![_317_HilbertLab — HILBERT RANGES](demo/Lazarus/Render_Demo/_317_HilbertLab/screenshot.jpg)

**`_318_ContourLab` — MARCHING SQUARES**

![_318_ContourLab — MARCHING SQUARES](demo/Lazarus/Render_Demo/_318_ContourLab/screenshot.jpg)

**`_319_RaycastLab` — RAYCAST CORRIDOR**

![_319_RaycastLab — RAYCAST CORRIDOR](demo/Lazarus/Render_Demo/_319_RaycastLab/screenshot.jpg)

**`_320_JuliaLab` — JULIA RASTER**

![_320_JuliaLab — JULIA RASTER](demo/Lazarus/Render_Demo/_320_JuliaLab/screenshot.jpg)

**`_321_FourierLab` — FOURIER EPICYCLES**

![_321_FourierLab — FOURIER EPICYCLES](demo/Lazarus/Render_Demo/_321_FourierLab/screenshot.jpg)

**`_322_Coord3DLab` — 3D COORDINATE LAB**

![_322_Coord3DLab — 3D COORDINATE LAB](demo/Lazarus/Render_Demo/_322_Coord3DLab/screenshot.jpg)

**`_323_ShadowWallLab` — Shadow Wall Lab**

![_323_ShadowWallLab — Shadow Wall Lab](demo/Lazarus/Render_Demo/_323_ShadowWallLab/screenshot.jpg)

**`_324_Scene3DGraph` — 3D Scene Graph**

![_324_Scene3DGraph — 3D Scene Graph](demo/Lazarus/Render_Demo/_324_Scene3DGraph/screenshot.jpg)

**`_325_Scene3DStage` — 3D Scene Stage**

![_325_Scene3DStage — 3D Scene Stage](demo/Lazarus/Render_Demo/_325_Scene3DStage/screenshot.jpg)

**`_326_UIKitchen` — UI Kitchen**

![_326_UIKitchen — UI Kitchen](demo/Lazarus/Render_Demo/_326_UIKitchen/screenshot.jpg)

**`_327_WindowStack` — Window Stack**

![_327_WindowStack — Window Stack](demo/Lazarus/Render_Demo/_327_WindowStack/screenshot.jpg)

**`_328_TextStudio` — Text Studio**

![_328_TextStudio — Text Studio](demo/Lazarus/Render_Demo/_328_TextStudio/screenshot.jpg)

**`_329_FormFlow` — Form Flow**

![_329_FormFlow — Form Flow](demo/Lazarus/Render_Demo/_329_FormFlow/screenshot.jpg)

**`_330_MenuLab` — Menu Lab**

![_330_MenuLab — Menu Lab](demo/Lazarus/Render_Demo/_330_MenuLab/screenshot.jpg)

**`_331_ClipLab` — Clip Lab**

![_331_ClipLab — Clip Lab](demo/Lazarus/Render_Demo/_331_ClipLab/screenshot.jpg)

**`_332_ItemList` — Item List**

![_332_ItemList — Item List](demo/Lazarus/Render_Demo/_332_ItemList/screenshot.jpg)

**`_333_Gallery` — Gallery**

![_333_Gallery — Gallery](demo/Lazarus/Render_Demo/_333_Gallery/screenshot.jpg)

**`_334_FlyIn` — Fly-in**

![_334_FlyIn — Fly-in](demo/Lazarus/Render_Demo/_334_FlyIn/screenshot.jpg)

**`_335_AppShell` — App Shell**

![_335_AppShell — App Shell](demo/Lazarus/Render_Demo/_335_AppShell/screenshot.jpg)

**`_336_AutoSize` — Auto Size**

![_336_AutoSize — Auto Size](demo/Lazarus/Render_Demo/_336_AutoSize/screenshot.jpg)


### Lazarus（LCL） · CVTool_Demo（78 台）— 计算机视觉算子

**`_601_CvTool_Overview` — CVTOOL capability board**

![_601_CvTool_Overview — CVTOOL capability board](demo/Lazarus/CVTool_Demo/_601_CvTool_Overview/screenshot.jpg)

**`_602_CvTool_GrayThreshold` — Grey, colour and threshold**

![_602_CvTool_GrayThreshold — Grey, colour and threshold](demo/Lazarus/CVTool_Demo/_602_CvTool_GrayThreshold/screenshot.jpg)

**`_603_CvTool_Filters` — Denoise filters**

![_603_CvTool_Filters — Denoise filters](demo/Lazarus/CVTool_Demo/_603_CvTool_Filters/screenshot.jpg)

**`_604_CvTool_Edges` — Edge operators**

![_604_CvTool_Edges — Edge operators](demo/Lazarus/CVTool_Demo/_604_CvTool_Edges/screenshot.jpg)

**`_605_CvTool_Morphology` — Morphology operators**

![_605_CvTool_Morphology — Morphology operators](demo/Lazarus/CVTool_Demo/_605_CvTool_Morphology/screenshot.jpg)

**`_606_CvTool_Components` — Components and moments**

![_606_CvTool_Components — Components and moments](demo/Lazarus/CVTool_Demo/_606_CvTool_Components/screenshot.jpg)

**`_607_CvTool_Geometry` — Resample and warp**

![_607_CvTool_Geometry — Resample and warp](demo/Lazarus/CVTool_Demo/_607_CvTool_Geometry/screenshot.jpg)

**`_608_CvTool_Corners` — Corner detectors**

![_608_CvTool_Corners — Corner detectors](demo/Lazarus/CVTool_Demo/_608_CvTool_Corners/screenshot.jpg)

**`_609_CvTool_Matching` — ORB and BRISK matching**

![_609_CvTool_Matching — ORB and BRISK matching](demo/Lazarus/CVTool_Demo/_609_CvTool_Matching/screenshot.jpg)

**`_610_CvTool_SiftSurf` — SIFT and SURF**

![_610_CvTool_SiftSurf — SIFT and SURF](demo/Lazarus/CVTool_Demo/_610_CvTool_SiftSurf/screenshot.jpg)

**`_611_CvTool_Hough` — Hough circles**

![_611_CvTool_Hough — Hough circles](demo/Lazarus/CVTool_Demo/_611_CvTool_Hough/screenshot.jpg)

**`_612_CvTool_TemplateMatch` — Template matching**

![_612_CvTool_TemplateMatch — Template matching](demo/Lazarus/CVTool_Demo/_612_CvTool_TemplateMatch/screenshot.jpg)

**`_613_CvTool_Codes` — QR and EAN-13**

![_613_CvTool_Codes — QR and EAN-13](demo/Lazarus/CVTool_Demo/_613_CvTool_Codes/screenshot.jpg)

**`_614_CvTool_InpaintClahe` — Inpaint and CLAHE**

![_614_CvTool_InpaintClahe — Inpaint and CLAHE](demo/Lazarus/CVTool_Demo/_614_CvTool_InpaintClahe/screenshot.jpg)

**`_615_CvTool_MserBlobHog` — MSER, blobs and HOG**

![_615_CvTool_MserBlobHog — MSER, blobs and HOG](demo/Lazarus/CVTool_Demo/_615_CvTool_MserBlobHog/screenshot.jpg)

**`_616_CvTool_Pipeline` — One pipeline, end to end**

![_616_CvTool_Pipeline — One pipeline, end to end](demo/Lazarus/CVTool_Demo/_616_CvTool_Pipeline/screenshot.jpg)

**`_617_CvTool_Invariants` — Invariants and exactness**

![_617_CvTool_Invariants — Invariants and exactness](demo/Lazarus/CVTool_Demo/_617_CvTool_Invariants/screenshot.jpg)

**`_618_CvTool_Resample` — Resampling: kernels, aliasing, pyramids**

![_618_CvTool_Resample — Resampling: kernels, aliasing, pyramids](demo/Lazarus/CVTool_Demo/_618_CvTool_Resample/screenshot.jpg)

**`_619_CvTool_BinaryDesc` — Binary descriptors: Brisk and Orb**

![_619_CvTool_BinaryDesc — Binary descriptors: Brisk and Orb](demo/Lazarus/CVTool_Demo/_619_CvTool_BinaryDesc/screenshot.jpg)

**`_620_CvTool_ColorRange` — Colour spaces and range masks**

![_620_CvTool_ColorRange — Colour spaces and range masks](demo/Lazarus/CVTool_Demo/_620_CvTool_ColorRange/screenshot.jpg)

**`_621_CvTool_Arithmetic` — Pixel arithmetic, LUT, normalise**

![_621_CvTool_Arithmetic — Pixel arithmetic, LUT, normalise](demo/Lazarus/CVTool_Demo/_621_CvTool_Arithmetic/screenshot.jpg)

**`_622_CvTool_Border` — Border extrapolation and polar warp**

![_622_CvTool_Border — Border extrapolation and polar warp](demo/Lazarus/CVTool_Demo/_622_CvTool_Border/screenshot.jpg)

**`_623_CvTool_Contours` — Contours, hulls and shape matching**

![_623_CvTool_Contours — Contours, hulls and shape matching](demo/Lazarus/CVTool_Demo/_623_CvTool_Contours/screenshot.jpg)

**`_624_CvTool_ShapeFit` — Fitting geometry to contours**

![_624_CvTool_ShapeFit — Fitting geometry to contours](demo/Lazarus/CVTool_Demo/_624_CvTool_ShapeFit/screenshot.jpg)

**`_625_CvTool_Histogram` — Histograms, statistics, reductions**

![_625_CvTool_Histogram — Histograms, statistics, reductions](demo/Lazarus/CVTool_Demo/_625_CvTool_Histogram/screenshot.jpg)

**`_626_CvTool_Segment` — Flood fill, k-means, watershed, grabcut**

![_626_CvTool_Segment — Flood fill, k-means, watershed, grabcut](demo/Lazarus/CVTool_Demo/_626_CvTool_Segment/screenshot.jpg)

**`_627_CvTool_GeometryOps` — Flip, transpose, rotate, concat, subpix**

![_627_CvTool_GeometryOps — Flip, transpose, rotate, concat, subpix](demo/Lazarus/CVTool_Demo/_627_CvTool_GeometryOps/screenshot.jpg)

**`_628_CvTool_Filters2D` — Custom kernels, separable, variance, gabor**

![_628_CvTool_Filters2D — Custom kernels, separable, variance, gabor](demo/Lazarus/CVTool_Demo/_628_CvTool_Filters2D/screenshot.jpg)

**`_629_CvTool_Motion3D` — Phase correlate, optical flow, homography, projection**

![_629_CvTool_Motion3D — Phase correlate, optical flow, homography, projection](demo/Lazarus/CVTool_Demo/_629_CvTool_Motion3D/screenshot.jpg)

**`_630_CvTool_PhotoColor` — Otsu, Hough lines, seamless clone, HLS**

![_630_CvTool_PhotoColor — Otsu, Hough lines, seamless clone, HLS](demo/Lazarus/CVTool_Demo/_630_CvTool_PhotoColor/screenshot.jpg)

**`_631_CvTool_ChannelsAlg` — Channels and linear algebra**

![_631_CvTool_ChannelsAlg — Channels and linear algebra](demo/Lazarus/CVTool_Demo/_631_CvTool_ChannelsAlg/screenshot.jpg)

**`_632_CvTool_DerivModes` — Derivative kernels, threshold modes, undistortion**

![_632_CvTool_DerivModes — Derivative kernels, threshold modes, undistortion](demo/Lazarus/CVTool_Demo/_632_CvTool_DerivModes/screenshot.jpg)

**`_633_CvTool_Pyramid` — Gaussian pyramid, exactly**

![_633_CvTool_Pyramid — Gaussian pyramid, exactly](demo/Lazarus/CVTool_Demo/_633_CvTool_Pyramid/screenshot.jpg)

**`_634_CvTool_Clahe` — CLAHE, tile by tile**

![_634_CvTool_Clahe — CLAHE, tile by tile](demo/Lazarus/CVTool_Demo/_634_CvTool_Clahe/screenshot.jpg)

**`_635_CvTool_FloodFill` — Flood fill, by the rules**

![_635_CvTool_FloodFill — Flood fill, by the rules](demo/Lazarus/CVTool_Demo/_635_CvTool_FloodFill/screenshot.jpg)

**`_636_CvTool_GrabCut` — GrabCut convergence**

![_636_CvTool_GrabCut — GrabCut convergence](demo/Lazarus/CVTool_Demo/_636_CvTool_GrabCut/screenshot.jpg)

**`_637_CvTool_Bilateral` — Bilateral, knob by knob**

![_637_CvTool_Bilateral — Bilateral, knob by knob](demo/Lazarus/CVTool_Demo/_637_CvTool_Bilateral/screenshot.jpg)

**`_638_CvTool_HoughGrid` — Hough accumulator resolution**

![_638_CvTool_HoughGrid — Hough accumulator resolution](demo/Lazarus/CVTool_Demo/_638_CvTool_HoughGrid/screenshot.jpg)

**`_639_CvTool_CannyParams` — Canny: aperture, hysteresis, L1 or L2**

![_639_CvTool_CannyParams — Canny: aperture, hysteresis, L1 or L2](demo/Lazarus/CVTool_Demo/_639_CvTool_CannyParams/screenshot.jpg)

**`_640_CvTool_KMeans` — K-means quantization: how many levels?**

![_640_CvTool_KMeans — K-means quantization: how many levels?](demo/Lazarus/CVTool_Demo/_640_CvTool_KMeans/screenshot.jpg)

**`_641_CvTool_Watershed` — Watershed: markers decide the basins**

![_641_CvTool_Watershed — Watershed: markers decide the basins](demo/Lazarus/CVTool_Demo/_641_CvTool_Watershed/screenshot.jpg)

**`_642_CvTool_HuMatch` — Hu moments: rotate, scale, match**

![_642_CvTool_HuMatch — Hu moments: rotate, scale, match](demo/Lazarus/CVTool_Demo/_642_CvTool_HuMatch/screenshot.jpg)

**`_643_CvTool_Surf` — SURF: threshold, octaves and invariance**

![_643_CvTool_Surf — SURF: threshold, octaves and invariance](demo/Lazarus/CVTool_Demo/_643_CvTool_Surf/screenshot.jpg)

**`_644_CvTool_Inpaint` — Inpaint: radius, hole width and method**

![_644_CvTool_Inpaint — Inpaint: radius, hole width and method](demo/Lazarus/CVTool_Demo/_644_CvTool_Inpaint/screenshot.jpg)

**`_645_CvTool_QrRobust` — QR: blur, scale, quiet zone, noise**

![_645_CvTool_QrRobust — QR: blur, scale, quiet zone, noise](demo/Lazarus/CVTool_Demo/_645_CvTool_QrRobust/screenshot.jpg)

**`_646_CvTool_BarcodeWalls` — Barcode: module width, rows, blur, tilt**

![_646_CvTool_BarcodeWalls — Barcode: module width, rows, blur, tilt](demo/Lazarus/CVTool_Demo/_646_CvTool_BarcodeWalls/screenshot.jpg)

**`_647_CvTool_HogGrid` — HOG: cell, block stride, bins**

![_647_CvTool_HogGrid — HOG: cell, block stride, bins](demo/Lazarus/CVTool_Demo/_647_CvTool_HogGrid/screenshot.jpg)

**`_648_CvTool_FlowParams` — Optical flow: window, levels, threshold**

![_648_CvTool_FlowParams — Optical flow: window, levels, threshold](demo/Lazarus/CVTool_Demo/_648_CvTool_FlowParams/screenshot.jpg)

**`_649_CvTool_ThresholdModes` — Threshold: level, auto, polarity**

![_649_CvTool_ThresholdModes — Threshold: level, auto, polarity](demo/Lazarus/CVTool_Demo/_649_CvTool_ThresholdModes/screenshot.jpg)

**`_650_CvTool_MorphShapes` — Morphology: shape, size, iteration**

![_650_CvTool_MorphShapes — Morphology: shape, size, iteration](demo/Lazarus/CVTool_Demo/_650_CvTool_MorphShapes/screenshot.jpg)

**`_651_CvTool_ComponentLabels` — Components: connectivity, area, stats**

![_651_CvTool_ComponentLabels — Components: connectivity, area, stats](demo/Lazarus/CVTool_Demo/_651_CvTool_ComponentLabels/screenshot.jpg)

**`_652_CvTool_HoughBins` — Hough: rho step, theta step, votes**

![_652_CvTool_HoughBins — Hough: rho step, theta step, votes](demo/Lazarus/CVTool_Demo/_652_CvTool_HoughBins/screenshot.jpg)

**`_653_CvTool_ResizeMethods` — Resize: nearest, linear, area, cubic**

![_653_CvTool_ResizeMethods — Resize: nearest, linear, area, cubic](demo/Lazarus/CVTool_Demo/_653_CvTool_ResizeMethods/screenshot.jpg)

**`_654_CvTool_BlurKernels` — Blur: box, gaussian, median, bilateral**

![_654_CvTool_BlurKernels — Blur: box, gaussian, median, bilateral](demo/Lazarus/CVTool_Demo/_654_CvTool_BlurKernels/screenshot.jpg)

**`_655_CvTool_RemapWarp` — Remap vs warpAffine**

![_655_CvTool_RemapWarp — Remap vs warpAffine](demo/Lazarus/CVTool_Demo/_655_CvTool_RemapWarp/screenshot.jpg)

**`_656_CvTool_DistanceFields` — Distance: L1, L2 and chamfer**

![_656_CvTool_DistanceFields — Distance: L1, L2 and chamfer](demo/Lazarus/CVTool_Demo/_656_CvTool_DistanceFields/screenshot.jpg)

**`_657_CvTool_ChannelPlanes` — Channels: split, merge, alpha**

![_657_CvTool_ChannelPlanes — Channels: split, merge, alpha](demo/Lazarus/CVTool_Demo/_657_CvTool_ChannelPlanes/screenshot.jpg)

**`_658_CvTool_AffineFit` — Affine and perspective fit**

![_658_CvTool_AffineFit — Affine and perspective fit](demo/Lazarus/CVTool_Demo/_658_CvTool_AffineFit/screenshot.jpg)

**`_659_CvTool_FilterExtra` — Separable, squared box, Gabor**

![_659_CvTool_FilterExtra — Separable, squared box, Gabor](demo/Lazarus/CVTool_Demo/_659_CvTool_FilterExtra/screenshot.jpg)

**`_660_CvTool_PolarShift` — Polar: rotation becomes a shift**

![_660_CvTool_PolarShift — Polar: rotation becomes a shift](demo/Lazarus/CVTool_Demo/_660_CvTool_PolarShift/screenshot.jpg)

**`_661_CvTool_Accumulators` — Accumulate, reduce, sort**

![_661_CvTool_Accumulators — Accumulate, reduce, sort](demo/Lazarus/CVTool_Demo/_661_CvTool_Accumulators/screenshot.jpg)

**`_662_CvTool_ShapeMetric` — MatchShapes: what it ignores**

![_662_CvTool_ShapeMetric — MatchShapes: what it ignores](demo/Lazarus/CVTool_Demo/_662_CvTool_ShapeMetric/screenshot.jpg)

**`_663_CvTool_GreyMorph` — Grey morphology: the probe wins**

![_663_CvTool_GreyMorph — Grey morphology: the probe wins](demo/Lazarus/CVTool_Demo/_663_CvTool_GreyMorph/screenshot.jpg)

**`_664_CvTool_ColorSpaces` — Colour spaces: HSV, HLS, back**

![_664_CvTool_ColorSpaces — Colour spaces: HSV, HLS, back](demo/Lazarus/CVTool_Demo/_664_CvTool_ColorSpaces/screenshot.jpg)

**`_665_CvTool_PyramidRecon` — Pyramids: what Laplacian puts back**

![_665_CvTool_PyramidRecon — Pyramids: what Laplacian puts back](demo/Lazarus/CVTool_Demo/_665_CvTool_PyramidRecon/screenshot.jpg)

**`_666_CvTool_MomentOrientation` — Moments: which way the blob points**

![_666_CvTool_MomentOrientation — Moments: which way the blob points](demo/Lazarus/CVTool_Demo/_666_CvTool_MomentOrientation/screenshot.jpg)

**`_667_CvTool_TransformAlgebra` — Affine algebra: order, pivot, inverse**

![_667_CvTool_TransformAlgebra — Affine algebra: order, pivot, inverse](demo/Lazarus/CVTool_Demo/_667_CvTool_TransformAlgebra/screenshot.jpg)

**`_668_CvTool_StatsNorms` — Statistics: norms, ties, 64 bit sums**

![_668_CvTool_StatsNorms — Statistics: norms, ties, 64 bit sums](demo/Lazarus/CVTool_Demo/_668_CvTool_StatsNorms/screenshot.jpg)

**`_669_CvTool_NormalizeModes` — Normalize: Alpha, Beta and four norms**

![_669_CvTool_NormalizeModes — Normalize: Alpha, Beta and four norms](demo/Lazarus/CVTool_Demo/_669_CvTool_NormalizeModes/screenshot.jpg)

**`_670_CvTool_BlobFilters` — Blobs: threshold, area, circularity**

![_670_CvTool_BlobFilters — Blobs: threshold, area, circularity](demo/Lazarus/CVTool_Demo/_670_CvTool_BlobFilters/screenshot.jpg)

**`_671_CvTool_MserScale` — MSER: delta, variation, both polarities**

![_671_CvTool_MserScale — MSER: delta, variation, both polarities](demo/Lazarus/CVTool_Demo/_671_CvTool_MserScale/screenshot.jpg)

**`_672_CvTool_TemplateAlgebra` — Template match: six methods, one peak**

![_672_CvTool_TemplateAlgebra — Template match: six methods, one peak](demo/Lazarus/CVTool_Demo/_672_CvTool_TemplateAlgebra/screenshot.jpg)

**`_673_CvTool_SvdRank` — PCA and SVD: rank, energy, conditioning**

![_673_CvTool_SvdRank — PCA and SVD: rank, energy, conditioning](demo/Lazarus/CVTool_Demo/_673_CvTool_SvdRank/screenshot.jpg)

**`_674_CvTool_HomographyFit` — Homography: four points, outliers, degenerate sets**

![_674_CvTool_HomographyFit — Homography: four points, outliers, degenerate sets](demo/Lazarus/CVTool_Demo/_674_CvTool_HomographyFit/screenshot.jpg)

**`_675_CvTool_CameraModel` — Camera model: Rodrigues, project, undistort**

![_675_CvTool_CameraModel — Camera model: Rodrigues, project, undistort](demo/Lazarus/CVTool_Demo/_675_CvTool_CameraModel/screenshot.jpg)

**`_676_CvTool_SiftScale` — SIFT: scale, orientation, descriptor**

![_676_CvTool_SiftScale — SIFT: scale, orientation, descriptor](demo/Lazarus/CVTool_Demo/_676_CvTool_SiftScale/screenshot.jpg)

**`_677_CvTool_FastArc` — FAST: the arc, the gate, the suppression**

![_677_CvTool_FastArc — FAST: the arc, the gate, the suppression](demo/Lazarus/CVTool_Demo/_677_CvTool_FastArc/screenshot.jpg)

**`_678_CvTool_FlipAxis` — Flip and transpose: mirrors, axes, handedness**

![_678_CvTool_FlipAxis — Flip and transpose: mirrors, axes, handedness](demo/Lazarus/CVTool_Demo/_678_CvTool_FlipAxis/screenshot.jpg)


### Lazarus（LCL） · Chart_Demo（18 台）— 图表族

**`_280_Chart_Overview` — Chart Capability Overview**

![_280_Chart_Overview — Chart Capability Overview](demo/Lazarus/Chart_Demo/_280_Chart_Overview/screenshot.jpg)

**`_281_Chart_Trends` — Trends, Gaps and Stacking**

![_281_Chart_Trends — Trends, Gaps and Stacking](demo/Lazarus/Chart_Demo/_281_Chart_Trends/screenshot.jpg)

**`_282_Chart_Distribution` — Distribution and Uncertainty**

![_282_Chart_Distribution — Distribution and Uncertainty](demo/Lazarus/Chart_Demo/_282_Chart_Distribution/screenshot.jpg)

**`_283_Chart_Classifier` — Classifier Evidence**

![_283_Chart_Classifier — Classifier Evidence](demo/Lazarus/Chart_Demo/_283_Chart_Classifier/screenshot.jpg)

**`_284_Chart_Financial` — Market and Portfolio Views**

![_284_Chart_Financial — Market and Portfolio Views](demo/Lazarus/Chart_Demo/_284_Chart_Financial/screenshot.jpg)

**`_285_Chart_Dashboard` — Eleven Small Multiples**

![_285_Chart_Dashboard — Eleven Small Multiples](demo/Lazarus/Chart_Demo/_285_Chart_Dashboard/screenshot.jpg)

**`_286_Chart_ThemeLab` — Theme Laboratory**

![_286_Chart_ThemeLab — Theme Laboratory](demo/Lazarus/Chart_Demo/_286_Chart_ThemeLab/screenshot.jpg)

**`_287_Chart_StressLab` — Dense Data Stress Lab**

![_287_Chart_StressLab — Dense Data Stress Lab](demo/Lazarus/Chart_Demo/_287_Chart_StressLab/screenshot.jpg)

**`_288_Chart_AnalyticsLab` — Analytics Workbench**

![_288_Chart_AnalyticsLab — Analytics Workbench](demo/Lazarus/Chart_Demo/_288_Chart_AnalyticsLab/screenshot.jpg)

**`_289_Chart_Solid3D` — Solid 3D Chart Gallery**

![_289_Chart_Solid3D — Solid 3D Chart Gallery](demo/Lazarus/Chart_Demo/_289_Chart_Solid3D/screenshot.jpg)

**`_290_Chart_Depth3D` — Depth 3D Chart Gallery**

![_290_Chart_Depth3D — Depth 3D Chart Gallery](demo/Lazarus/Chart_Demo/_290_Chart_Depth3D/screenshot.jpg)

**`_291_Chart_Effects2D` — 2D Effect Gallery**

![_291_Chart_Effects2D — 2D Effect Gallery](demo/Lazarus/Chart_Demo/_291_Chart_Effects2D/screenshot.jpg)

**`_292_Chart_Effects3D` — 3D Effect Gallery**

![_292_Chart_Effects3D — 3D Effect Gallery](demo/Lazarus/Chart_Demo/_292_Chart_Effects3D/screenshot.jpg)

**`_293_Chart_Effects2D_More` — 2D Effect Gallery II**

![_293_Chart_Effects2D_More — 2D Effect Gallery II](demo/Lazarus/Chart_Demo/_293_Chart_Effects2D_More/screenshot.jpg)

**`_294_Chart_Effects2D_Flow` — 2D Effect Gallery III**

![_294_Chart_Effects2D_Flow — 2D Effect Gallery III](demo/Lazarus/Chart_Demo/_294_Chart_Effects2D_Flow/screenshot.jpg)

**`_295_Chart_Effects3D_More` — 3D Effect Gallery II**

![_295_Chart_Effects3D_More — 3D Effect Gallery II](demo/Lazarus/Chart_Demo/_295_Chart_Effects3D_More/screenshot.jpg)

**`_296_ScriptChart_Overview` — Script Chart Overview**

![_296_ScriptChart_Overview — Script Chart Overview](demo/Lazarus/Chart_Demo/_296_ScriptChart_Overview/screenshot.jpg)

**`_297_Chart_CameraLab` — Chart Camera Lab**

![_297_Chart_CameraLab — Chart Camera Lab](demo/Lazarus/Chart_Demo/_297_Chart_CameraLab/screenshot.jpg)


### Lazarus（LCL） · FFMPEG_Demo（8 台）— FFmpeg 编解码与推拉流

**`_900_FFmpegVsPascalCodec` — FFmpeg vs Pascal codec compare lab**

![_900_FFmpegVsPascalCodec — FFmpeg vs Pascal codec compare lab](demo/Lazarus/FFMPEG_Demo/_900_FFmpegVsPascalCodec/screenshot.jpg)

**`_901_VclRenderEncodeLab` — VCL render + encode lab**

![_901_VclRenderEncodeLab — VCL render + encode lab](demo/Lazarus/FFMPEG_Demo/_901_VclRenderEncodeLab/screenshot.jpg)

**`_902_DecodePlaybackLab` — Decode playback lab**

![_902_DecodePlaybackLab — Decode playback lab](demo/Lazarus/FFMPEG_Demo/_902_DecodePlaybackLab/screenshot.jpg)

**`_903_SeekIndexLab` — Seek index lab**

![_903_SeekIndexLab — Seek index lab](demo/Lazarus/FFMPEG_Demo/_903_SeekIndexLab/screenshot.jpg)

**`_904_SeekDirectLab` — Seek direct lab**

![_904_SeekDirectLab — Seek direct lab](demo/Lazarus/FFMPEG_Demo/_904_SeekDirectLab/screenshot.jpg)

**`_905_LivePushLab` — Live push lab**

![_905_LivePushLab — Live push lab](demo/Lazarus/FFMPEG_Demo/_905_LivePushLab/screenshot.jpg)

**`_906_LivePullLab` — Live pull lab**

![_906_LivePullLab — Live pull lab](demo/Lazarus/FFMPEG_Demo/_906_LivePullLab/screenshot.jpg)

**`_907_LivePullGL` — Live pull, OpenGL presenter**

![_907_LivePullGL — Live pull, OpenGL presenter](demo/Lazarus/FFMPEG_Demo/_907_LivePullGL/screenshot.jpg)


### Lazarus（LCL） · h264_demo（3 台）— 纯 Pascal H.264

**`_001_H264_ReaderWriterLab` — H.264 reader / writer lab**

![_001_H264_ReaderWriterLab — H.264 reader / writer lab](demo/Lazarus/h264_demo/_001_H264_ReaderWriterLab/screenshot.jpg)

**`_002_H264_EncoderLab` — H.264 encoder lab**

![_002_H264_EncoderLab — H.264 encoder lab](demo/Lazarus/h264_demo/_002_H264_EncoderLab/screenshot.jpg)

**`_003_H264_DecoderLab` — H.264 decoder lab**

![_003_H264_DecoderLab — H.264 decoder lab](demo/Lazarus/h264_demo/_003_H264_DecoderLab/screenshot.jpg)


### Lazarus（LCL） · h265_demo（3 台）— 纯 Pascal H.265

**`_001_H265_ReaderWriterLab` — H.265 reader / writer lab**

![_001_H265_ReaderWriterLab — H.265 reader / writer lab](demo/Lazarus/h265_demo/_001_H265_ReaderWriterLab/screenshot.jpg)

**`_002_H265_EncoderLab` — H.265 encoder lab**

![_002_H265_EncoderLab — H.265 encoder lab](demo/Lazarus/h265_demo/_002_H265_EncoderLab/screenshot.jpg)

**`_003_H265_DecoderLab` — H.265 decoder lab**

![_003_H265_DecoderLab — H.265 decoder lab](demo/Lazarus/h265_demo/_003_H265_DecoderLab/screenshot.jpg)

---

## 授权与法律风险自评清单

> 本清单为工程自评，不构成法律意见，也不构成权利无瑕疵担保；使用或分发前请阅读根 `LICENSE`、`THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。

- **根许可**：GPL-3.0（见根目录 `LICENSE`）；第三方组件保留其原许可，已尽量登记在 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。
- **源码再分发**：保留根 `LICENSE`、版权声明、源文件头归属与第三方许可提示；修改第三方文件须保留原声明并注明修改。
- **二进制与模型分发**：随包附带本仓库的许可与第三方声明；若 Release 附件包含第三方库/模型，按上游要求附带其许可全文与归属。
- **商业/闭源分发**：GPL 代码及其衍生作品不得改为闭源专有许可；须按 GPL 提供对应源码并保留归属。第三方组件须逐项核对兼容性；未完成的以替换或取得授权为准。
- **专利与标准**：如涉及编解码、算法、模型或行业标准，仓库许可不授予专利许可，商业分发前自行做 FTO/专利评估。
- **无担保**：软件按“现状”提供，不附带适销性、特定用途适用性或不侵权担保，使用风险自担。
- **结论**：如不能接受上述任一残余风险，请先替换相关组件、取得授权或停止使用/分发。

## 关于作者

作者：老张（PassByYou888 / qq600585）· 起始年份：2024 · 维护中。欢迎 Issue / PR；采用前请自行编译验证。

---

### 历史说明

本仓库 `PassByYou888/zVision` 于 2019 年创建时为占位仓库（仅一份占位 README），2026-12-21 重构为 Z 系纯视觉开源库：从 zAnalysis 渲染闭包筛选光栅与渲染代码，并入 H.264 / H.265 / FFmpeg 绑定，从 `<demos>` / Q: 演示盘归集 419 台演示，保留 `Z.*` 命名。
