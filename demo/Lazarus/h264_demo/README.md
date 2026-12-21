# h264_demo — Lazarus 示例套件

Z.H264 纯 Pascal 编码器与解码器演示（Lazarus / LCL）：读写往返、编码器参数实验台与解码器参数实验台。

本套件在当前平台共收录 3 台 demo，每台都有独立的 `README.md` 与 `screenshot.jpg`；上层的 [demo/README.md](../../README.md) 汇总当前平台的全部 6 套，仓库根目录的 [README.md](../../../README.md) 底部铺开了全部截图。

## 生成工程与编译

本套件用 PascalMake 脚本 `pmmake.pms` 维护全部 `.dpr/.dproj` 或 `.lpr/.lpi` 工程文件，单元路径全部相对化，不依赖机器上的全局库路径。在本目录执行：

```
pmmake pmmake.pms --build --mode=Release
```

脚本会枚举 `_*\*.lpr`，对缺失工程生成、对已有工程按脚本矫正；可执行文件输出到套件下的 `Binary/`，中间文件输出到 `Temp/lib/`（均不入库）。

## 示例索引

### 001 · H.264 reader / writer lab

`_001_H264_ReaderWriterLab` — Standalone H.264 container round trip: TH264_Writer encodes synthetic frames into an Annex-B stream and TH264_Reader decodes it back with frames, seek and FitRect.

[查看说明与截图](_001_H264_ReaderWriterLab/README.md)

### 002 · H.264 encoder lab

`_002_H264_EncoderLab` — Parameter playground for Z.H264.Writer (TH264_Writer): rate control, GOP, profile and quality settings measured live.

[查看说明与截图](_002_H264_EncoderLab/README.md)

### 003 · H.264 decoder lab

`_003_H264_DecoderLab` — Parameter playground for Z.H264.Reader (TH264_Reader): decodes an Annex-B stream and inspects the NAL units and decoded frames.

[查看说明与截图](_003_H264_DecoderLab/README.md)
