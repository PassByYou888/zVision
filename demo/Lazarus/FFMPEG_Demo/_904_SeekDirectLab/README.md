# _904_SeekDirectLab · Seek direct lab

**套件**：`FFMPEG_Demo`　**平台**：Lazarus / LCL　**编号**：904　**类型**：LCL

![_904_SeekDirectLab — Seek direct lab](screenshot.jpg)

Lazarus port of the 904 FMX seek scene merged into one TDemoScene drawn into the shared GL host: adaptive layout, measurement slides, key map and media switches.

- 源码入口：`_904_SeekDirectLab.lpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Lazarus\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_904_SeekDirectLab.lpi`（先运行一次上述脚本生成或矫正）。
