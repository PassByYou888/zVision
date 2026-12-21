# _902_DecodePlaybackLab · Decode playback lab

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：902　**类型**：LCL

![_902_DecodePlaybackLab — Decode playback lab](screenshot.jpg)

Four bitstreams over one identical source (x264 / Z.H264, ippp and intra) are decoded with libavcodec and every decoded picture is measured with PSNR, then presented in switchable view modes (DIFF, SPLIT, BLINK, TRI).

- 源码入口：`_902_DecodePlaybackLab.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_902_DecodePlaybackLab.lpi`（先运行一次上述脚本生成或矫正）。
