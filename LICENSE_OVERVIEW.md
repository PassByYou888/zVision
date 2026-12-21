# zVision 许可协议统一说明

> 适用项目：`zVision`（GitHub：`PassByYou888/zVision`）
> 规范版本：Z 系 GitHub 开源项目《许可协议统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `c800662`（整理前 HEAD）；本文件只汇总许可事实，不替代根 `LICENSE` 与第三方许可原文，也不构成法律意见。

## 1. 结论速览

- 项目定位：Object Pascal 纯视觉综合库（渲染、Chart、CVTool、H.264/H.265、FFmpeg 绑定）+ 419 台演示
- 根许可：**GPL-3.0-or-later（根 LICENSE 与 README_en 明确 or later）**
- SPDX 标识：`GPL-3.0-or-later`
- 版权归属：Copyright (C) 2024-2026 老张（PassByYou888）；第三方版权归各权利人
- 根许可全文：`LICENSE`（GNU GPL v3.0 全文；README 许可段声明 GPL-3.0-or-later）
- 第三方材料登记：`THIRD_PARTY_NOTICES.md` 逐项清单 + `LICENSES/` 许可全文
- 许可结构：GPL-3.0-or-later 主许可 + 第三方/派生组件原许可（已登记并附全文）
- 商业分发关注度：**中**。第三方与派生已登记并附全文；帧内编解码专利、FFmpeg 动态库、内置字体与 Serpent 等仍需自行评估。

## 2. 原创部分与许可范围

`Source/` 由 Z 系母体代码（以 zAnalysis 的渲染闭包为底）按“只留视觉”筛选组装，沿用母体 `Z.*` 命名；包含作者原创的 Z 基础库、光栅库、渲染引擎、H.264/H.265 编解码器与 FFmpeg 绑定，也包含第三方组件，不是全部作者原创。

## 3. 第三方组件与派生来源

- 图形与图像：AGG 2.4 / AggPasMod（AGG 2.4 Public License）、pascal_jls（MIT）、CharLS 参考（BSD-3-Clause）、IJG JPEG（IJG License）、libwebp 派生（BSD-3-Clause，Google）。
- H.264 / H.265：`Source/h264/Z.h264.*`（含 Fev H.264 GPLv3-or-later 来源）与 `Source/h265/Z.h265.*`（含 FFmpeg HEVC LGPL-2.1-or-later 派生）。
- 基础组件：JsonDataObjects（MIT）、mbed TLS Blowfish（Apache-2.0）、MD5 汇编（MPL-2.0 或 LGPL-3.0-or-later）、Google Snappy（BSD-3-Clause）。
- `Source/ffmpeg/Z.FFMPEG.*` 为作者编写的 FFmpeg 9.0.2 动态库绑定；预编译 FFmpeg 共享库作为 GitHub Release 附件分发，源码树不含 FFmpeg 源码或二进制。
- 本仓库为纯视觉仓库，已剔除 MediaKit、MiniAudio、BASS 接口声明、SoundInterfaceInBass 及依赖音频的 FFmpeg 播放器单元。
- 完整逐项见 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/`（AGG-2.4、Apache-2.0、BSD-3-Clause-CharLS、BSD-3-Clause-libwebp、IJG、LGPL-2.1、LGPL-3.0、MIT 等）。

## 4. 非代码资产、预编译产物与外部依赖

- 419 台演示工程、各自 README 与 `screenshot.jpg`；截图来自源 demo 盘的历史运行记录（非本快照全量运行生成）。
- Win64 汇编/对象文件随仓；内置字体等资源边界见 notices。

## 5. 专利、标准与名称

- H.264/AVC、H.265/HEVC 等标准涉及独立专利许可体系；GPL 只涉及版权，不授予专利许可。
- 商业分发编解码器或相关硬件/应用前需自行做专利许可评估。

## 6. 分发义务与使用前自评

- 分发源码或二进制前：保留 `LICENSE`、版权声明与源文件头归属；随分发附带仓库现有 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/` 中的第三方声明与全文。如项目为 GPL 许可，须按 GPLv3 提供对应源码并沿用同一许可。
- 修改第三方文件时：保留原版权头与许可声明，并注明修改内容与日期。
- 商业分发、闭源集成、应用商店或硬件内置前：逐项核对第 3、4、5 节的第三方条款与专利状态；GPL 项目不得把衍生作品改为闭源专有许可。
- 不接受任一残余风险时：先替换相关组件或取得授权，否则不要使用或分发。

## 7. 残余风险与待办

- 419 台演示只做编译验证，未逐台运行；截图来自历史运行记录，不代表当前快照的运行期验收。
- 内置字体资源、Serpent 等残余边界见 notices；FFmpeg 绑定需目标系统提供匹配的 FFmpeg 9.0.2 动态库。
- 未实测 Linux/macOS/移动平台、Delphi 旧版本、FMX/VCL 后端在 FPC 下、LCL 后端在 Delphi 下。

## 8. 维护规则

- 根 `LICENSE` 是根许可的唯一权威文本；本文件只做汇总，冲突时以根许可与第三方原文为准。
- 新增或升级第三方代码、资源、预编译产物时，同步更新 `THIRD_PARTY_NOTICES.md`、`LICENSES/`、源文件头与本文件。
- 第三方许可不得被根许可覆盖或重写；不得删除上游版权头与许可文本。
- 修改本文件须更新整理日期与基线提交。

## 9. 声明

本文件不构成法律意见，不提供专利 FTO 分析，也不构成权利无瑕疵担保。采用前请按自身使用场景核对全部许可原文；有商业或合规疑问时咨询专业律师。
