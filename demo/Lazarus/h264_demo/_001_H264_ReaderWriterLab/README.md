# _001_H264_ReaderWriterLab · H.264 reader / writer lab

**套件**：`h264_demo`　**平台**：Lazarus / LCL　**编号**：1　**类型**：LCL

![_001_H264_ReaderWriterLab — H.264 reader / writer lab](screenshot.jpg)

Standalone H.264 container round trip: TH264_Writer encodes synthetic frames into an Annex-B stream and TH264_Reader decodes it back with frames, seek and FitRect.

- 源码入口：`_001_H264_ReaderWriterLab.lpr`
- 套件索引：[h264_demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\h264_demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_001_H264_ReaderWriterLab.lpi`（先运行一次上述脚本生成或矫正）。
