# zVision 平台、编译器与兼容性统一规范

> 适用项目：`zVision`（GitHub：`PassByYou888/zVision`）
> 规范版本：Z 系 GitHub 开源项目《平台与编译器兼容性统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `c800662`（整理前 HEAD）；证据来自仓库 README、`docs/`、`THIRD_PARTY_NOTICES.md` 与本次文件扫描。

## 1. 规范摘要

- 项目定位：Object Pascal 纯视觉综合库（渲染、Chart、CVTool、H.264/H.265、FFmpeg 绑定）+ 419 台演示
- 实现语言：Object Pascal（Delphi 37 与 FPC 3.2.2 Delphi 模式；Win64 x64 汇编/对象）
- 已验证平台与编译器：见第 3 节（只列仓库有记录者）。
- 源码设计或可移植目标：2 条，见第 4 节。
- 明确不支持或未实测：3 条，见第 4 节。
- 统一结论：Windows x64 上 Delphi 37 199/199 与 FPC 3.2.2/Lazarus 220/220 演示编译通过（仅编译）；其他平台未验证。

## 2. 兼容性分级图例

- L1 运行级验证：已在目标 OS/CPU 上编译并实际运行测试、演示或自测通过。
- L2 编译级验证：已在目标 OS/CPU 上编译链接通过，但未运行或仅少量运行。
- L3 源码可用、未记录实测：源码或构建脚本面向该目标，但仓库内没有可核实的构建/运行记录；对外不宣称已支持。
- L4 明确不支持/不适用：编译期拒绝、文档明确不支持或不在项目职责范围。

## 3. 已验证环境

- Windows x64（Delphi 37.0 Win64 与 FPC 3.2.2 + Lazarus，pmmake）：核心单元冒烟 FPC 编译 520,096 行、31.5 秒、退出码 0。
- 419 台演示全量编译（Release）：Delphi 37.0 `tree=199 ok=199 failed=0 skipped=0 jobs=4`（Render_Demo 99、CVTool_Demo 78、Chart_Demo 17、FFMPEG_Demo 5）；FPC 3.2.2 / Lazarus `tree=224 ok=224 failed=0 skipped=0 jobs=8`（220 台演示 + 4 个 GDI 文本探针），220 台演示全部产出可执行文件。
- 工程由 10 个 `pmmake.pms` 统一生成/矫正：199 个 `.dproj` + 220 个 `.lpi`，全部使用相对搜索路径。

## 4. 源码设计目标、未验证平台与不支持项

源码设计或可移植目标：

- 源码按 Delphi / FPC 双编译器与 FMX/VCL/LCL 接口组织；目标为 Windows x64。
- FFmpeg 绑定需要目标系统提供 FFmpeg 9.0.2 动态库；H.264/H.265 为纯 Pascal 实现，x64 SIMD 用随仓 `.asm`/`.s`/`.obj`。

未验证或明确不支持：

- Linux、macOS、移动平台：未实测。
- Delphi 旧版本（XE 系列等）：未验证；FMX/VCL 后端在 FPC 下、LCL 后端在 Delphi 下未验证。
- 演示的逐台运行期界面功能：未在本快照验证。

## 5. 编译器、语言模式与构建链

- Delphi 37.0 Win64 与 FPC 3.2.2 / Lazarus（Delphi 模式）；工程文件已随仓，也可用 pmmake 重建。
- `Source/` 共 567 个文件、402 个 `.pas` 单元、约 33.1 万行 Pascal；`Z.*` 为唯一命名空间，不含任何音频单元。

## 6. 运行时与外部依赖

- Windows x64 桌面环境；FMX/VCL/LCL 与 OpenGL 系统库按演示而定。
- FFmpeg 演示需目标系统提供 FFmpeg 9.0.2 动态库（作为 Release 附件）；其余视觉功能为纯 Pascal。

## 7. 兼容性边界与已知限制

- 只做编译验证；419 台演示未逐台运行，截图来自历史运行记录。
- FFmpeg 绑定与 FFmpeg 动态库版本需匹配 9.0.2；其他 FFmpeg 版本不保证。
- 其他平台需自行移植验证。

## 8. 构建与验证入口

- 用 Delphi 37 打开 `.dproj` 或 Lazarus 打开 `.lpi`；整树编译用 `pmmake --build-tree=<demo 子目录> --jobs=N --mode=Release`。
- 重新生成工程：用对应 `pmmake.pms`（10 个）执行 `pmmake ...`，工程内均为相对搜索路径。
- FFmpeg 演示前先获取 FFmpeg 9.0.2 共享库并配置到运行搜索路径。

## 9. 复核记录与维护规则

- 本文件整理日期：2026-12-21；整理前基线提交：`c800662`。
- 本次整理只新增说明文档，不改动源码、工程文件或构建脚本，不把 L2/L3 结论升级为运行级验证。
- 若在目标平台完成真实运行验证，请补充：OS 与版本、CPU 架构、编译器与版本、构建命令、运行或自测结果、日期，再把相应目标从 L2/L3 上调。
- 新增目标平台、编译器版本或条件编译分支时，须同步更新本文件与 README；若只记录理论可移植性，必须明确标注 L3 而非“已支持”。
