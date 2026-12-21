# _903_SeekIndexLab · Seek index lab

**套件**：`FFMPEG_Demo`　**平台**：Delphi / VCL　**编号**：903　**类型**：VCL

![_903_SeekIndexLab — Seek index lab](screenshot.jpg)

Random access: builds a seek index over a real MP4 and checks that seeking to time T produces the same picture as playing up to T.

- 源码入口：`_903_SeekIndexLab.dpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Delphi\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_903_SeekIndexLab.dproj`（先运行一次上述脚本生成或矫正）。
