# h265_demo — Lazarus 示例套件

Z.H265（HEVC）纯 Pascal 编码器与解码器演示（Lazarus / LCL）：读写往返、编码器参数实验台与解码器参数实验台。

本套件在当前平台共收录 3 台 demo，每台都有独立的 `README.md` 与 `screenshot.jpg`；上层的 [demo/README.md](../../README.md) 汇总当前平台的全部 6 套，仓库根目录的 [README.md](../../../README.md) 底部铺开了全部截图。

## 生成工程与编译

本套件用 PascalMake 脚本 `pmmake.pms` 维护全部 `.dpr/.dproj` 或 `.lpr/.lpi` 工程文件，单元路径全部相对化，不依赖机器上的全局库路径。在本目录执行：

```
pmmake pmmake.pms --build --mode=Release
```

脚本会枚举 `_*\*.lpr`，对缺失工程生成、对已有工程按脚本矫正；可执行文件输出到套件下的 `Binary/`，中间文件输出到 `Temp/lib/`（均不入库）。

## 示例索引

### 001 · H.265 reader / writer lab

`_001_H265_ReaderWriterLab` — Standalone H.265 container round trip: Z.h265.Writer encodes synthetic frames into a stream and Z.h265.Reader decodes it back frame by frame.

[查看说明与截图](_001_H265_ReaderWriterLab/README.md)

### 002 · H.265 encoder lab

`_002_H265_EncoderLab` — Parameter playground for Z.h265.Writer (TH265_Writer), the HEVC encoder: rate control, GOP and quality settings measured live.

[查看说明与截图](_002_H265_EncoderLab/README.md)

### 003 · H.265 decoder lab

`_003_H265_DecoderLab` — Parameter playground for Z.h265.Reader (TH265_Reader), the HEVC decoder: decodes a stream and inspects the frames it returns.

[查看说明与截图](_003_H265_DecoderLab/README.md)
