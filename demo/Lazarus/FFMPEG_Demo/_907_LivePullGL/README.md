# _907_LivePullGL · Live pull, OpenGL presenter

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：907　**类型**：LCL

![_907_LivePullGL — Live pull, OpenGL presenter](screenshot.jpg)

Same wire and receiver as 906, but the decoded frame is handed to TDrawEngine_OpenGL as a texture and every number on the window is drawn by the same engine inside the same GL canvas.

- 源码入口：`_907_LivePullGL.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)
- 截图说明：截图为演示运行输出的帧抓拍

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_907_LivePullGL.lpi`（先运行一次上述脚本生成或矫正）。
