program _901_VclRenderEncodeLab;

{
  RENDER -> ENCODE -> DECODE LAB - program entry (demo 901).

  TWO FACES, ONE MEASUREMENT
  --------------------------
  The Delphi build created its report form as the main form and opened the
  interactive experiment window only when asked for with -ui.  This port keeps
  that split:

    (no switch)             the report page: runs the lab once, draws the five
                            lane cards and the rate-distortion page, writes
                            <exe>_report.png and <exe>_report_rd.png
    -ui / --ui              the experiment window: nothing is measured until RUN,
                            with quantiser, frame count, GOP and sweep as
                            controls

  The window itself, the command line, the PNG and the run log belong to
  ..\Common\_FFMPEG_Host.pas, so every demo in this set leaves the same account
  behind:

    --auto [--frame N]      measure in the first paint, write <exe>_frame_NN.png
    --ui-shot[=name.png]    one still of the page
    --ui-log                pointer and key events to <exe>_ui.log
    --p0=N --p1=N --p2=N    frames, QP, sweep on/off

  The page units are _901_VclRenderEncode.Report.pas (default),
  _901_VclRenderEncode.Ui.pas (interactive), _901_VclRenderEncode.Lanes.pas
  (measurement), _901_VclRenderEncode.Rd.pas (rate-distortion maths) and
  _901_LabUi.Kit.pas (framework-free widget layer).
}

{$MODE DELPHI}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils,
  _FFMPEG_Kit,
  _FFMPEG_Host,
  _901_VclRenderEncode.Report,
  _901_VclRenderEncode.Ui;
{$R *.res}

var
  Scene: TDemoScene;
  Code: Integer;
  I: Integer;

function Wants_Ui: Boolean;
begin
  Result := False;
  for I := 1 to ParamCount do
      if SameText(ParamStr(I), '-ui') or SameText(ParamStr(I), '--ui') then
          Exit(True);
end;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  if Wants_Ui then
      Scene := TLabUi.Create
  else
      Scene := TReportUi.Create;
  { 60 ms: neither page animates on its own.  They need the timer to drain a
    worker queue, to run the report after its first frame, and to keep the
    spinner moving while a long encode is inside libx265. }
  Code := Run_Page(Scene, 60);
  Scene.Free;
  Halt(Code);
end.
