# _900_FFmpegVsPascalCodec · FFmpeg vs Pascal codec compare lab

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：900　**类型**：LCL

![_900_FFmpegVsPascalCodec — FFmpeg vs Pascal codec compare lab](screenshot.jpg)

Lanes compare the FFmpeg encoders (libx264 / libx265 through Z.FFMPEG.Writer) with the in-tree Z.H264 and Z.H265 encoders on the same footage, reporting file size, PSNR and encode time side by side.

- 源码入口：`_900_FFmpegVsPascalCodec.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_900_FFmpegVsPascalCodec.lpi`（先运行一次上述脚本生成或矫正）。
