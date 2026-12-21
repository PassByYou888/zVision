# _003_H265_DecoderLab · H.265 decoder lab

**套件**：`h265_demo`　**平台**：Lazarus / LCL　**编号**：3　**类型**：LCL

![_003_H265_DecoderLab — H.265 decoder lab](screenshot.jpg)

Parameter playground for Z.h265.Reader (TH265_Reader), the HEVC decoder: decodes a stream and inspects the frames it returns.

- 源码入口：`_003_H265_DecoderLab.lpr`
- 套件索引：[h265_demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\h265_demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_003_H265_DecoderLab.lpi`（先运行一次上述脚本生成或矫正）。
