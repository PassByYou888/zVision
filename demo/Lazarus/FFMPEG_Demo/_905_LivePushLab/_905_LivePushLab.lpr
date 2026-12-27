program _905_LivePushLab;

{
  905  live push  -  RTMP / RTSP publisher, Lazarus / FPC build
  ============================================================

  The Delphi twin of this demo is S:\ZAI_Demo\_179_ffmpeg_pusher_LivePush.  Both
  exist because Z.FFMPEG.Pusher.pas has to be proven under two compilers, and a
  library that only compiles under one of them is half delivered.

  Run with no argument to see the window; pass -auto:<seconds> to run it
  unattended, which writes <exe>_screen.png and <exe>_run.log next to the exe.
}

{$MODE DELPHI}{$H+}

uses
  Interfaces, Forms, LCLType,
  _905_LivePushForm;
{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '905  live push';
  { CreateForm streams the designed .lfm.  Application.Initialize has to have
    run first, otherwise the widgetset has no window class yet and streaming
    fails with "window class not found". }
  Application.CreateForm(TLivePushForm, LivePushForm);
  Application.Run;
  Halt(LivePushForm.Exit_Code);
end.