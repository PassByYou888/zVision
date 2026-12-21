# _904_SeekIndexFMX · Seek index FMX scene

**套件**：`FFMPEG_Demo`　**平台**：Delphi / FMX　**编号**：904　**类型**：FMX

![_904_SeekIndexFMX — Seek index FMX scene](screenshot.jpg)

The FMX scene of the seek lab: everything on screen is drawn by TDrawEngine through TDrawEngineInterface_FMX, one Render() call lays out the page and also produces the 1600 x 900 still.

- 源码入口：`_904_SeekIndexFMX.dpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)
- 截图说明：截图取自同编号 Lazarus 版面（Delphi 版未随包附带截图）

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Delphi\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_904_SeekIndexFMX.dproj`（先运行一次上述脚本生成或矫正）。
