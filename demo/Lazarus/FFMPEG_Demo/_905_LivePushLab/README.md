# _905_LivePushLab · Live push lab

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：905　**类型**：LCL

![_905_LivePushLab — Live push lab](screenshot.jpg)

Publishes a generated test pattern to an RTMP or RTSP server through Z.FFMPEG.Pusher and shows what the publisher is doing while it does it.

- 源码入口：`_905_LivePushLab.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)
- 截图说明：截图为演示运行输出的帧抓拍

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_905_LivePushLab.lpi`（先运行一次上述脚本生成或矫正）。
