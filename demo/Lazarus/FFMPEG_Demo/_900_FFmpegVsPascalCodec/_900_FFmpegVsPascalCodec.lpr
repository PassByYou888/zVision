program _900_FFmpegVsPascalCodec;

{
  CODEC COMPARE LAB - program entry (demo 900).

  The page and the measurement engine are in _900_FFmpegVsPascalCodecForm.pas
  and _900_CodecCompare.Lanes.pas; the window, the command line, the PNG and the
  run log belong to ..\Common\_FFMPEG_Host.pas.  Nothing is configured here that
  a demo could disagree about.

  Command line (see the host for the full contract):
    (no switch)            live window, nothing measured until RUN
    --auto [--frame N]     measure in the first paint, write <exe>_frame_NN.png
    --ui-shot[=name.png]   one still of the page
    --ui-log               pointer and key events to <exe>_ui.log
    --work-dir=DIR         where bitstreams, previews and ui.log are written
}

{$MODE DELPHI}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils,
  _FFMPEG_Host,
  _900_FFmpegVsPascalCodecForm;
{$R *.res}

var
  Scene: TCodecCompareScene;
  Code: Integer;
begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Scene := TCodecCompareScene.Create;
  { 60 ms: the page has no animation of its own, it only needs to drain the
    worker queue and repaint while the encoders run. }
  Code := Run_Page(Scene, 60);
  Scene.Free;
  Halt(Code);
end.
