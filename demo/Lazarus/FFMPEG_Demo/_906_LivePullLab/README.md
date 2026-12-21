# _906_LivePullLab · Live pull lab

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：906　**类型**：LCL

![_906_LivePullLab — Live pull lab](screenshot.jpg)

Receives an RTSP or RTMP stream through Z.FFMPEG.Reader and shows the decoded picture together with the numbers the receiver measured; the viewing end of the 905 link.

- 源码入口：`_906_LivePullLab.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)
- 截图说明：截图为演示运行输出的帧抓拍

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_906_LivePullLab.lpi`（先运行一次上述脚本生成或矫正）。
