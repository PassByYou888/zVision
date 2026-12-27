program _903_SeekIndexLab;

{
  SEEK INDEX LAB - program entry (demo 903, Lazarus/FPC port).

  THE DEMO
  --------
  A random access certification bench. The clip is decoded once, in order, to
  learn what every frame really is (time, keyflag, picture type, luma sum), then
  the file is asked for every frame by that frame's own timestamp and the
  picture that comes back is compared with what the sequential pass saw. The
  page reports how many seeks landed on their own frame.

  ONE PAGE
  --------
  The Delphi build was a VCL form with a self painting surface. The port is the
  same single page: the page unit owns the lab, the tables, the contact sheet and
  the interaction, and this file only starts the shared host:

    (no switches)           the window: a clip is read in the background, then
                            every panel is live; click, wheel, arrows, N/P,
                            HOME/END, O, R, S, F1
    --media=<clip>          which clip to certify (relative to the exe folder)
    --step=<n>              certify every Nth frame
    --sel=<n>               frame selected at start
    --help                  start with the guide open
    --busy                  the "reading the clip" page, frozen, for capture
    --ui-shot [name]        one still of the page, then exit
    --ui-log                pointer and key events to <exe>_ui.log

  Everything this program reads or writes sits beside the executable and is
  named after it:

    <exe>_data.mp4     the clip, copied next to the exe
    <exe>_screen.png   the page at exit
    <exe>_run.log      the command line, then the whole measurement
    <exe>_ui.log       input events, when asked for

  The timer is 60 ms: this page measures and redraws a raster, it does not play
  25 frames a second, so the host's default cadence is the right one.
}

{$MODE DELPHI}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils,
  _FFMPEG_Kit,
  _FFMPEG_Host,
  _903_SeekIndex.Page;
{$R *.res}

var
  Scene: TDemoScene;
  Code: Integer;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Scene := TSeekScene.Create;
  Code := Run_Page(Scene, 60);
  Scene.Free;
  Halt(Code);
end.
