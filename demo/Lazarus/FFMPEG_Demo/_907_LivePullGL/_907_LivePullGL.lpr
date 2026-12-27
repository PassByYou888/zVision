program _907_LivePullGL;

{
  907  live pull, presented by the ZEngine OpenGL control  -  Lazarus / FPC
  ========================================================================

  The same receiver as 906 (X:\ffmpeg\Z.FFMPEG.Reader.pas), pointed at an RTSP or
  RTMP source, with one deliberate difference in the last centimetre: the decoded
  frame is handed to TDrawEngine_OpenGL (X:\Render\LCL_Opengl) as a texture
  instead of being StretchBlt'ed into a TPaintBox by GDI, and every number shown
  on the window is drawn by the same OpenGL engine inside the same canvas.

  WHY THIS DEMO EXISTS
  --------------------
  906 measured itself and found the ceiling was not the network and not the
  decoder: a 15 fps repaint gate in the demo, a 10.7 ms HALFTONE StretchBlt, and
  a TTimer that really fires 32 times a second.  Fixing those reached 25 fps at
  720p, but the picture still crosses the CPU twice per frame (decode -> raster ->
  DIB -> GDI blit).  This demo takes the other road on purpose: the raster becomes
  a GL texture and the scaling is done by the rasterizer, so the CPU resample and
  the GDI blit disappear from the frame budget.

  Whether that is actually faster depends on the machine, and the window says so:
  it prints the GL renderer string and the texture size limit, and it measures
  flush and swap separately from the draw.  On a host with a vendor ICD the GL
  path is the cheap one; on a host that only has Microsoft's software rasterizer
  the GL path is the expensive one.  Both are real answers, and the demo reports
  which one it found instead of assuming.

  Run with no argument to see the window; pass -auto:<seconds> to run it
  unattended, which writes <exe>_frame.png (the GL buffer read back) and
  <exe>_run.log next to the exe.
}

{$MODE DELPHI}{$H+}

uses
  Interfaces, Forms, LCLType,
  _907_LivePullGLForm;
{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '907  live pull / OpenGL presenter';
  { CreateForm streams the designed .lfm.  The GL control is a component like any
    other in that file, so its class is registered by the form unit before this
    line runs; see the initialization section there. }
  Application.CreateForm(TLivePullGLForm, LivePullGLForm);
  Application.Run;
  Halt(LivePullGLForm.Exit_Code);
end.