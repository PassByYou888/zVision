# zVision

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [zpascal.net/capabilities.html?cat=vision](https://zpascal.net/capabilities.html?cat=vision) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/zVision/issues)

> Chinese version: [README.md](README.md) | English version: [README_en.md](README_en.md)

> **Development philosophy: human-centered, AI-assisted.** All of Lao Zhang's projects follow this principle: without AI, people can still competently take over and continue the existing development. For example, you can take a repository's code and carry on development completely independently of AI, relying on the source code, documentation and standard engineering workflows; AI is a force that accelerates development, not a barrier to taking over a project.

**zVision is the standalone pure-vision library of the Z family: Object Pascal (Delphi / FPC-Lazarus) rendering engine, raster system, image-processing operators, pure Pascal H.264 / H.265 codecs and dynamic FFmpeg 9.0.2 bindings. It keeps the original `Z.*` unit names, ships NO audio support and NO MediaKit, and is licensed under GPL-3.0.**

> **To download the FFmpeg 9.0.2 prebuilt shared libraries, go to GitHub Releases: <https://github.com/PassByYou888/zVision/releases>.** Prebuilt binaries are not stored in the source tree; the same binaries are also published at [Z-Raster Releases v1.0.0](https://github.com/PassByYou888/Z-Raster/releases/tag/v1.0.0) with an identical ABI.

---

## What is in this repository

- **Raster system**: `Z.MemoryRaster` (`TMRaster` in-memory raster, pixel formats, font and text rasterization, geometry drawing), built-in PNG / JPEG / WEBP / JPEG-LS codecs, and 60 `Z.MemoryRaster.CVTOOL.*` image-processing / computer-vision units (filters, morphology, edges, corners, feature matching, optical flow, segmentation, QR / barcode and more).
- **Vector rasterizer**: `Z.Agg.*`, 134 units — the Pascal port of AGG 2.4 (AggPasMod): paths, strokes, scanlines, clipping, gradients, pattern filters, pixel-format adaptors.
- **Rendering engine**: `Z.DrawEngine` with 2D drawing, the 31-unit `Z.DrawEngine.Chart.*` chart family, `Z.DrawEngine.ScriptChart.*`, `Z.DrawEngine.Coord3D*`, the 12-unit `Z.DrawEngine.UI.*` widget / window system, `Z.DrawEngine.Node`, `PictureViewer`, `BoxListTool`, and FMX / VCL / LCL (including OpenGL) UI backends.
- **Pure Pascal video codecs**: `Source/h264` (decoder, encoder, Reader / Writer, Y4M, x64 SIMD assembly) and `Source/h265` (HEVC decoder, encoder, Reader / Writer, x64 SIMD).
- **FFmpeg bindings**: `Source/ffmpeg/Z.FFMPEG.*` dynamically loads FFmpeg 9.0.2 shared libraries and provides Reader (demux + decode), Writer (encode + mux), Pusher (live push), GPU (hardware acceleration), ExtractTool and DataMarshal.
- **419 runnable demos**: Delphi 4 suites / 199 demos + Lazarus 6 suites / 220 demos, each with `README.md` and `screenshot.jpg`; every screenshot is laid out at the end of this file.
- **Vision only**: no MediaKit, no MiniAudio, no BASS, no `Z.Sound.*` / `SoundInterface`, no audio-dependent FFmpeg player units; a full-text search of `Source/` for audio-backend symbols hits 0 files.

### Typical use cases

- Embedding self-drawn controls, 2D / 3D vector rendering and data-visualization charts in Delphi (FMX / VCL) or Lazarus / FPC (LCL) desktop applications.
- Pure Pascal, dependency-free image codec, rasterization and CV operator processing.
- Decoding H.264 / H.265 bitstreams straight into raster frames in the rendering pipeline, or handling containers, encoding, decoding and streaming with FFmpeg.
- Using the vision layer standalone without pulling in MediaKit's application framework or audio stack.

### Relation to zAnalysis and Z-Raster

- **zAnalysis** is the statistics / data-analysis library (`Source/Learn`, Learn_Demo / Industry_Demo). zVision's `Source` starts from zAnalysis' render closure (`Source/Render` plus the base closure) and follows its layout (`Source/` + `demo/<Platform>/<Suite>/_NNN_Name/`), one README + screenshot per demo, and PascalMake-generated projects.
- **Z-Raster** is the "full" raster and rendering library exported through CodeBuilder + PRP and renamed to `ZR.*`, still shipping audio components (MiniAudio, BASS, Player). zVision does not rename (keeps `Z.*`), adds the `h264` / `h265` / `ffmpeg` folders with their demo suites, and removes audio and MediaKit entirely.

---

## Repository layout

- `Source/` — 567 files: 402 `.pas` units (~331k lines of Pascal), 133 `.inc`, plus `.asm / .s / .obj` SIMD sources, bitmap font resources `.RES / .zFont`, `.rc`, one Lazarus package `.lpk`. By layer: root 59 `.pas` (~131k lines, base closure), `Render/` 274 `.pas` (~162k lines), `h264/` 36 `.pas` (~15.3k lines), `h265/` 17 `.pas` (~8.9k lines), `ffmpeg/` 7 `.pas` + 14 `.inc` (~9.3k lines).
- `demo/` — 419 demos (Delphi 199 + Lazarus 220), each suite with `pmmake.pms`, `Common/` and `README.md`, each demo with `README.md` and `screenshot.jpg`. Index: [demo/README.md](demo/README.md).
- `docs/ARCHITECTURE.md` — layers, folder responsibilities, backend ownership and the exclusion list.
- `source-data/README.md` — origin, filtering rules, tool paths and verification record.
- `LICENSE` (GPL-3.0), `THIRD_PARTY_NOTICES.md`, `LICENSES/`, `llms.txt`, `README.md`, `README_en.md`.

---

## Architecture

```mermaid
flowchart TB
  DEMO["demo/ 419 (Delphi 199 · Lazarus 220)"] --> BACKEND
  DEMO --> CODEC
  subgraph BACKEND["UI backends (one per platform)"]
    B1["FMX / VCL (Delphi)"]
    B2["LCL Control / Image / OpenGL (Lazarus)"]
  end
  BACKEND --> DE["DrawEngine Z.DrawEngine*: 2D, Chart.*, ScriptChart.*, UI.*, Coord3D"]
  DE --> RASTER["Raster Z.MemoryRaster*: PNG / JPEG / WEBP / JPEG-LS, CVTOOL.* 60 units"]
  DE --> AGG["Vector rasterizer Z.Agg.* 134 units"]
  DE --> H264["Source/h264: Z.h264.* codec + Reader / Writer"]
  DE --> H265["Source/h265: Z.h265.* codec + Reader / Writer"]
  subgraph CODEC["Video and containers"]
    H264
    H265
    FF["Source/ffmpeg: Z.FFMPEG.* Reader / Writer / Pusher / GPU"]
  end
  CODEC --> RASTER
  RASTER --> BASE["Base closure (Source root, 59 units): Z.Core, Z.PascalStrings, Z.MemoryStream, Z.Geometry2D / 3D, Z.ZDB2, Z.Cipher ..."]
  AGG --> BASE
```

- **Base closure**: `Z.Core`, `Z.PascalStrings`, `Z.UPascalStrings`, `Z.MemoryStream`, `Z.ListEngine`, `Z.Geometry2D / 3D`, `Z.ZDB* / Z.ZDB2*`, `Z.Cipher / Z.MD5 / Z.AES`, `Z.LZ4 / Z.Snappy / Z.Compress`, `Z.Json` and more.
- **Raster system**: raster container `Z.MemoryRaster`, codecs (PNG / JPEG / WEBP / JLS), CVTOOL operators, AGG vector rasterizer.
- **Rendering engine**: 2D drawing, chart family, script charts, 3D coordinates, UI widget system, picture viewer; backends `DrawInterfaceInFMX`, `DrawInterfaceInVCL` (Delphi) and `LCLDrawEngineControl`, `LCLDrawEngineImage`, `LCL_Opengl` (Lazarus).
- **Video codecs**: pure Pascal H.264 / H.265 codecs with `Z.DrawEngine.H264 / H265 / Y4M` rendering bridges.
- **FFmpeg bindings**: `Z.FFMPEG.*` dynamically loads FFmpeg 9.0.2 (ABI majors avutil 61 / avcodec 63 / avformat 63 / avfilter 12 / avdevice 63 / swscale 10 / swresample 7).

Unit-level details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

---

## Demos: 419 runnable projects

`demo/` contains 419 demos for Delphi and Lazarus. Every demo keeps its source, `.dproj` / `.lpi`, `README.md` and `screenshot.jpg`; all screenshots are shown in the "Full screenshot gallery" section below.

- **Render_Demo** (Delphi 99, Lazarus 110): render engine and raster labs — 2D primitives, vector paths, typography, procedural textures, 3D wireframes, image codec quality, ZUI widgets, charts and ScriptChart, LCL OpenGL windows.
- **CVTool_Demo** (Delphi 78, Lazarus 78): one demo per `Z.MemoryRaster.CVTOOL.*` area — threshold, filters, edges, morphology, features, template matching, optical flow, QR codes.
- **Chart_Demo** (Delphi 17, Lazarus 18): the `Z.DrawEngine.Chart.*` family — line / area / bar / pie / scatter / candle / box / heatmap / ROC / histogram / 3D surface and solid / dashboard / themes / stress tests.
- **FFMPEG_Demo** (Delphi 5, Lazarus 8): FFmpeg 9.0.2 vs pure Pascal codecs, VCL render + encode, decode playback, seek index, live push / pull, OpenGL presenter.
- **h264_demo** (Lazarus 3): pure Pascal H.264 read / write round trip, encoder and decoder labs.
- **h265_demo** (Lazarus 3): pure Pascal H.265 (HEVC) read / write round trip, encoder and decoder labs.

Each suite has a `pmmake.pms` (PascalMake `discover` mode) that generates / corrects all project files with relative unit paths:

```
pmmake demo\Lazarus\h264_demo\pmmake.pms --build --mode=Release
pmmake demo\Delphi\Render_Demo\pmmake.pms --build --mode=Release
```

Whole-tree build: `pmmake --build-tree=<demo subfolder> --jobs=N --mode=Release`. You can also open the `.dproj` in Delphi 37 or the `.lpi` in Lazarus. See each demo's `README.md` and [demo/README.md](demo/README.md).

---

## Download FFmpeg 9.0.2 prebuilt libraries

`Source/ffmpeg/Z.FFMPEG.*` binds **FFmpeg 9.0.2** (avutil 61 / avcodec 63 / avformat 63 / avfilter 12 / avdevice 63 / swscale 10 / swresample 7). Binaries are not in the source tree: **get them from GitHub Releases <https://github.com/PassByYou888/zVision/releases>, or reuse the identical-ABI packages from [Z-Raster v1.0.0](https://github.com/PassByYou888/Z-Raster/releases/tag/v1.0.0).**

- Per-platform archives: `win64`, `win32`, `winarm64`, `linux64`, `linux-arm64`, `linux-loongarch64`, `freebsd-x64`, `macos-x64`, `macos-arm64`, `android-arm64` (`.7z`).
- Usage: extract and call `Load_ffmpeg('<extracted>/<platform>')`, or copy the 7 shared libraries beside the executable / onto `PATH`.
- `win64` is the official gyan.dev full build (with libx264 / libx265); other platforms are self-built with `--enable-gpl --enable-libx264`. Packages are distributed under GPL v3 with `LICENSE.txt`, `README.md` and `SHA256SUMS.txt` inside.
- FFMPEG_Demo projects (e.g. `_900_FFmpegVsPascalCodec`) need the win64 libraries for their FFmpeg parts; the pure Pascal h264_demo / h265_demo do not depend on FFmpeg.

---

## Minimal integration

Add the needed `Source` folders to the compiler unit search path (Delphi Library Path or FPC `-Fu` / `-Fi`):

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

- Unit paths: `Source`, `Source/Render`, `Source/h264`, `Source/h265`, `Source/ffmpeg`, plus the UI backend folder for your platform (Delphi: `DrawInterfaceInFMX`, `DrawInterfaceInVCL`; Lazarus: `LCLDrawEngineControl`, `LCLDrawEngineImage`, `LCL_Opengl`).
- Units pull in `{$I Z.Define.inc}`; under FPC use Delphi mode (`-Mdelphi`) — the generated demo projects already do.
- Video to raster: `Z.h264.Reader` / `Z.h265.Reader` / `Z.FFMPEG.Reader` deliver frames that can be drawn or saved through `Z.DrawEngine.H264` / `H265` / `Y4M` or `Z.MemoryRaster`.

---

## Build and verification

All compile verification for the current version was done on Windows x64 (Delphi 37.0 Win64, FPC 3.2.2 + Lazarus, PascalMake `pmmake`):

- **Core unit smoke compile**: FPC 3.2.2 (Delphi mode) compiled the core units of the `Source` root, the non-UI part of `Source/Render`, `Source/h264`, `Source/h265` and `Source/ffmpeg` in one pass (520,096 lines, 31.5 s, exit code 0).
- **All 419 demos built in Release mode (`pmmake --build-tree=<demo subfolder> --mode=Release`)**:
  - Delphi 37.0: `tree=199 ok=199 failed=0 skipped=0 jobs=4 elapsed=1020.0s` (Render_Demo 99, CVTool_Demo 78, Chart_Demo 17, FFMPEG_Demo 5) — 199 executables produced.
  - FPC 3.2.2 / Lazarus: 224 `.lpi` files were enumerated (220 demos + 4 GDI text probe projects under `Render_Demo\Common`, not part of the repository): `tree=224 ok=224 failed=0 skipped=0 jobs=8 elapsed=1067.9s` — all 220 demos produced executables (Render_Demo 110, CVTool_Demo 78, Chart_Demo 18, FFMPEG_Demo 8, h264_demo 3, h265_demo 3).
  - Project files were generated / corrected by the ten `pmmake.pms` scripts: 199 `.dproj` + 220 `.lpi`, all using relative unit search paths.
- **Compile-only verification**: the 419 demos were not run one by one; screenshots come from historical runs on the source demo drives `<demos>` / Q: (the Delphi `_904` screenshot reuses the same-numbered Lazarus layout, noted in its README). Build outputs (`Binary/`, `Temp/`) are not committed.

---

## Status and boundaries

- `Source/` currently has 567 files, 402 `.pas` units, ~331k lines; `Z.*` is the only unit namespace and no audio unit is present (full-text search for `Z.MiniAudio / Z.Sound.Bass / Z.SoundInterface / Bass_Init / MediaKit` hits 0 files).
- Verified: Windows x64 — FPC 3.2.2 (Delphi mode) smoke compile of the core units, plus Delphi 37.0 and FPC 3.2.2 / Lazarus builds of the 419 demos (numbers in the section above).
- Not tested: Linux / macOS / mobile targets, older Delphi (XE series), FMX / VCL backends under FPC, LCL backends under Delphi, and run-time GUI behaviour of the demos (compile-only verification; screenshots come from historical runs on the source demo drives).
- The FFmpeg binding needs matching FFmpeg 9.0.2 shared libraries on the target system; H.264 / H.265 are pure Pascal with x64 SIMD `.asm / .s / .obj` files in the tree.

---

## Third-party components, licensing and risk notes

- Root `LICENSE` is **GNU General Public License v3.0 (GPL-3.0)**.
- Third-party origins, copyrights and license texts for `Z.Agg.*` (AGG 2.4 / AggPasMod), `Z.JLS.*` (pascal_jls / CharLS), `Z.MemoryRaster.JPEG.*` (IJG), `Z.MemoryRaster.WEBP.*` (libwebp), `Z.h264.*` (Z-H264 / Fev) and `Z.h265.*` (FFmpeg HEVC derived + Z-H265) are listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) and [`LICENSES/`](LICENSES/).
- **H.264 (AVC) and H.265 (HEVC) are patent-protected standards**: commercial distribution of codecs may require patent-pool licenses in some countries. GPL-3.0 covers copyright only and grants no patent license.
- **FFmpeg** is released under LGPL / GPL depending on the build; keep its notices when redistributing FFmpeg shared libraries.
- Licenses of the original fonts behind the embedded bitmap font cache resources are not recorded in this repository; verify or replace them before commercial distribution.
- Provided "as is", without warranty of any kind; nothing here is legal advice.

---

## Third-party components, licenses and risk notes

- The root `LICENSE` is the **GNU General Public License v3.0 or later (GPL-3.0-or-later)**; redistribution or modification must comply with its terms.
- Third-party components include `Z.Agg.*` (AGG 2.4 / AggPasMod, AGG 2.4 Public License), `Z.JLS.*` (pascal_jls MIT / CharLS BSD-3-Clause), `Z.MemoryRaster.JPEG.*` (IJG License), `Z.MemoryRaster.WEBP.*` (libwebp, BSD-3-Clause), `Z.h264.*` (Z-H264 / Fev H.264, GPL-3.0-or-later), `Z.h265.*` (FFmpeg HEVC-derived, LGPL-2.1-or-later; plus Z-H265), JsonDataObjects (MIT), mbed TLS Blowfish (Apache-2.0), MD5 assembly (MPL-2.0 or LGPL-3.0-or-later), and the Serpent reference port (no explicit upstream license text attached; residual risk). See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) and [`LICENSES/`](LICENSES/).
- **OpenCV provenance (60 CVTool units)**: 57 of the 60 `Z.MemoryRaster.CVTOOL.*` units cite OpenCV `modules/...` paths or say `Ported from` in their headers; OpenCV 4.x **Apache-2.0** (earlier 3.x: BSD-3-Clause) applies, so retain OpenCV copyright, NOTICE, modification statements and license text (`LICENSES/Apache-2.0.txt`).
- **Historical AES / Int128**: `Source/Z.AES.pas` and `Source/Z.Int128.pas` still carry historical attribution notes to EldoS / Alexander Ionov and eStreamSoftware/delphi-int128 respectively and have not been replaced with clean-room rewrites; treat their attribution as a residual risk.
- **H.264 (AVC) and H.265 (HEVC) are patent-encumbered video coding standards**: commercial distribution may require patent-pool licenses in some jurisdictions. GPL-3.0 covers copyright only and grants no patent license; evaluate before commercial use.
- **FFmpeg** is distributed under LGPL/GPL depending on build configuration; keep its notices when using or distributing FFmpeg shared libraries. The embedded bitmap font cache resources lack original font license records; verify or replace before commercial release.
- This repository is provided "as is", without warranties of any kind; this section is not legal advice.

---

## License

GNU General Public License v3.0 or later — see [LICENSE](LICENSE).

---

## Related projects

- Full raster and rendering library: [Z-Raster](https://github.com/PassByYou888/Z-Raster)
- Data analysis and statistics: [zAnalysis](https://github.com/PassByYou888/zAnalysis)
- Video libraries: [Z-H264](https://github.com/PassByYou888/Z-H264), [Z-H265](https://github.com/PassByYou888/Z-H265)
- Application framework: [Z-MediaKit](https://github.com/PassByYou888/Z-MediaKit) (not included here)
- Build tool: [Z-PasMake](https://github.com/PassByYou888/Z-PasMake)

---

## Technology Systems

Classified by source files:

- Rendering & Graphics (S09)
- H.264 Video Codec (S13)
- H.265 / HEVC Video Codec (S14)
- FFmpeg & Media Playback (S15)
- Object Data & Storage (S02)
- Core Library (S01)

---

## Code Statistics

- Code lines (non-empty, non-comment): 688,064
- Physical lines: 868,735
- Code files: 1,636
- Language breakdown: Pascal 684,406 (99.5%); ASM 3,592 (0.5%); Shell/Bat/PS 66 (0.0%)
- Counting rules: code lines are non-empty, non-comment lines; binaries and form/project descriptor files are excluded.

---

## Hypothetical AI Regeneration Cost Estimate

> Note: This repository was not necessarily written entirely by AI; much of the code may be human-written. The figures below are only a hypothetical budget for regenerating the entire codebase with AI from scratch, not actual expenses. Based on December 2026 API list prices (1 USD ≈ 7.1 CNY), assuming daytime work (no DeepSeek off-peak discount) and, based on statistical estimates, an average of 3 or more failed attempts per project; here we conservatively assume 3 failures (1 success + 3 failed retries = 4 attempts in total), with 5x source tokens for input and 2x for output per attempt, excluding caching and Batch discounts.
>
> No project is conjured out of thin air: every project is built through repeated failures, setbacks, and retries, which is the normal way an AI agent develops software. Before agents and the AI era became mainstream, the author also frequently overturned his own designs and architectures; each overturn was a step forward, and each overturn meant starting over from scratch. Traces of this evolution can be seen in projects such as ZServer4D and in the path from ZNet to ZNetV2.

- Source size: about 8,506,190 tokens (estimated at 3.34 characters/token)
- Estimated token consumption: about 170,123,800 input tokens, about 68,049,520 output tokens
- DeepSeek (deepseek-v4-pro daytime): about ¥3,368 ($474)
- Claude (Claude Sonnet 5.5/5.6): about ¥7,247 ($1,021)
- GPT (GPT-6.2 Sol): about ¥7,247 ($1,021)

---

## Full screenshot gallery

All 419 demos are shown below, grouped by platform and suite. Every picture is the `screenshot.jpg` stored beside the demo; usage, click paths and build steps are in [demo/README.md](demo/README.md) and each demo's own `README.md`.

### Delphi · Render_Demo (99 demos) — Render engine & raster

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

### Delphi · CVTool_Demo (78 demos) — Computer vision operators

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

### Delphi · Chart_Demo (17 demos) — Chart family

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

### Delphi · FFMPEG_Demo (5 demos) — FFmpeg codec & streaming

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

### Lazarus · Render_Demo (110 demos) — Render engine & raster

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

### Lazarus · CVTool_Demo (78 demos) — Computer vision operators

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

### Lazarus · Chart_Demo (18 demos) — Chart family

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

### Lazarus · FFMPEG_Demo (8 demos) — FFmpeg codec & streaming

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

### Lazarus · h264_demo (3 demos) — Pure Pascal H.264

**`_001_H264_ReaderWriterLab` — H.264 reader / writer lab**

![_001_H264_ReaderWriterLab — H.264 reader / writer lab](demo/Lazarus/h264_demo/_001_H264_ReaderWriterLab/screenshot.jpg)

**`_002_H264_EncoderLab` — H.264 encoder lab**

![_002_H264_EncoderLab — H.264 encoder lab](demo/Lazarus/h264_demo/_002_H264_EncoderLab/screenshot.jpg)

**`_003_H264_DecoderLab` — H.264 decoder lab**

![_003_H264_DecoderLab — H.264 decoder lab](demo/Lazarus/h264_demo/_003_H264_DecoderLab/screenshot.jpg)

### Lazarus · h265_demo (3 demos) — Pure Pascal H.265

**`_001_H265_ReaderWriterLab` — H.265 reader / writer lab**

![_001_H265_ReaderWriterLab — H.265 reader / writer lab](demo/Lazarus/h265_demo/_001_H265_ReaderWriterLab/screenshot.jpg)

**`_002_H265_EncoderLab` — H.265 encoder lab**

![_002_H265_EncoderLab — H.265 encoder lab](demo/Lazarus/h265_demo/_002_H265_EncoderLab/screenshot.jpg)

**`_003_H265_DecoderLab` — H.265 decoder lab**

![_003_H265_DecoderLab — H.265 decoder lab](demo/Lazarus/h265_demo/_003_H265_DecoderLab/screenshot.jpg)

---

## Author

Lao Zhang (PassByYou888 / qq600585) · since 2024 · maintained. Issues and PRs welcome; please build and verify before adopting.

---

### History

The repository `PassByYou888/zVision` was a placeholder created in 2019 (a single stub README). On 2026-12-21 it was rebuilt into the Z-family pure-vision library: raster and rendering code selected from zAnalysis' render closure, H.264 / H.265 / FFmpeg bindings merged in, 419 demos collected from the `<demos>` / Q: demo drives, keeping the `Z.*` names.
