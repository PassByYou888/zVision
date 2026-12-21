# _901_VclRenderEncodeLab · VCL render + encode lab

**套件**：`FFMPEG_Demo`　**平台**：Delphi / VCL　**编号**：901　**类型**：VCL

![_901_VclRenderEncodeLab — VCL render + encode lab](screenshot.jpg)

A Z.DrawEngine scene is rasterized off screen into consecutive frames, then five encoders write real files that are decoded back and compared with the source picture (PSNR, size, time).

- 源码入口：`_901_VclRenderEncodeLab.dpr`
- 套件索引：[FFMPEG_Demo 总索引](../README.md)

## 编译与运行

本目录的工程文件由 PascalMake（`pmmake`）脚本统一生成与矫正，全部使用相对路径：

```
pmmake demo\Delphi\FFMPEG_Demo\pmmake.pms --build --mode=Release
```

也可以直接打开本目录的 `_901_VclRenderEncodeLab.dproj`（先运行一次上述脚本生成或矫正）。
