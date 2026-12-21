# _001_H265_ReaderWriterLab · H.265 reader / writer lab

**套件**：`h265_demo`　**平台**：Lazarus / LCL　**编号**：1　**类型**：LCL

![_001_H265_ReaderWriterLab — H.265 reader / writer lab](screenshot.jpg)

Standalone H.265 container round trip: Z.h265.Writer encodes synthetic frames into a stream and Z.h265.Reader decodes it back frame by frame.

- 源码入口：`_001_H265_ReaderWriterLab.lpr`
- 套件索引：[h265_demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\h265_demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_001_H265_ReaderWriterLab.lpi`（先运行一次上述脚本生成或矫正）。
