# _002_H264_EncoderLab · H.264 encoder lab

**套件**：`h264_demo`　**平台**：Lazarus / LCL　**编号**：2　**类型**：LCL

![_002_H264_EncoderLab — H.264 encoder lab](screenshot.jpg)

Parameter playground for Z.H264.Writer (TH264_Writer): rate control, GOP, profile and quality settings measured live.

- 源码入口：`_002_H264_EncoderLab.lpr`
- 套件索引：[h264_demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\h264_demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_002_H264_EncoderLab.lpi`（先运行一次上述脚本生成或矫正）。
