# FFMPEG_Demo — Delphi 示例套件

Z.FFMPEG 与 Z.H264 / Z.H265 编解码联动演示：编解码对照、离屏渲染编码、解码回放与随机访问索引（Delphi / FMX 与 VCL）。

本套件在当前平台共收录 5 台 demo，每台都有独立的 `README.md` 与 `screenshot.jpg`；上层的 [demo/README.md](../../README.md) 汇总当前平台的全部 4 套，仓库根目录的 [README.md](../../../README.md) 底部铺开了全部截图。

## 生成工程与编译

本套件用 PascalMake 脚本 `pmmake.pms` 维护全部 `.dpr/.dproj` 或 `.lpr/.lpi` 工程文件，单元路径全部相对化，不依赖机器上的全局库路径。在本目录执行：

```
pmmake pmmake.pms --build --mode=Release
```

脚本会枚举 `_*\*.dpr`，对缺失工程生成、对已有工程按脚本矫正；可执行文件输出到套件下的 `Binary/`，中间文件输出到 `Temp/lib/`（均不入库）。

## 示例索引

### 900 · FFmpeg vs Pascal codec compare lab

`_900_FFmpegVsPascalCodec` — Lanes compare the FFmpeg encoders (libx264 / libx265 through Z.FFMPEG.Writer) with the in-tree Z.H264 and Z.H265 encoders on the same footage, reporting file size, PSNR and encode time side by side.

[查看说明与截图](_900_FFmpegVsPascalCodec/README.md)

### 901 · VCL render + encode lab

`_901_VclRenderEncodeLab` — A Z.DrawEngine scene is rasterized off screen into consecutive frames, then five encoders write real files that are decoded back and compared with the source picture (PSNR, size, time).

[查看说明与截图](_901_VclRenderEncodeLab/README.md)

### 902 · Decode playback lab

`_902_DecodePlaybackLab` — Four bitstreams over one identical source (x264 / Z.H264, ippp and intra) are decoded with libavcodec and every decoded picture is measured with PSNR, then presented in switchable view modes (DIFF, SPLIT, BLINK, TRI).

[查看说明与截图](_902_DecodePlaybackLab/README.md)

### 903 · Seek index lab

`_903_SeekIndexLab` — Random access: builds a seek index over a real MP4 and checks that seeking to time T produces the same picture as playing up to T.

[查看说明与截图](_903_SeekIndexLab/README.md)

### 904 · Seek index FMX scene

`_904_SeekIndexFMX` — The FMX scene of the seek lab: everything on screen is drawn by TDrawEngine through TDrawEngineInterface_FMX, one Render() call lays out the page and also produces the 1600 x 900 still.

[查看说明与截图](_904_SeekIndexFMX/README.md)
