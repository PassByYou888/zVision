program _902_DecodePlaybackLab;

{
  DECODE PLAYBACK LAB - program entry (demo 902, Lazarus/FPC port).

  ONE PAGE, NO SECOND WINDOW
  --------------------------
  The Delphi build was an FMX form with a full page PaintBox and one timer.
  There is nothing in this demo that needs a second window, so the port is a
  single page:

    (no switch)             the player: nothing is measured until RUN; play,
                            pause, step, scrub, split, blink, diff, err, tri
    --auto                  measure in the first paint, then write the report
    --ui-shot[=name.png]    one still of the page, through the renderer
    --ui-log                pointer and key events, plus the page's own state,
                            to <exe>_ui.log
    --size=480x360          source size for the next run
    --a= --b= --c=          the three seats, as lane index
    --view=A|BLINK|SPLIT|DIFF|ERR|TRI
    --frame=24 --split=0.33 --split2=0.66

  Every one of those page switches is read by the page unit itself: the host
  parses only the automation switches and deliberately leaves the rest alone, so
  a page switch never has to be known to a shared unit.

  The window, the command line, the exit PNG and the run log belong to
  ..\Common\_FFMPEG_Host.pas, so every demo in this set leaves the same account
  behind:

    <exe>_run.log      command line, then the page's whole measurement, at exit
    <exe>_screen.png   the page at exit
    <exe>_view_*.png   one still per view mode, automation only
    <exe>_ui.log       input events and page state, when asked for
    <exe>_*.es         the four elementary streams the lab encoded

  The timer is 20 ms, not 60: playback runs at 25 fps and a 60 ms timer would
  quantise it to 16.7 fps and make every scrub feel late.  This is the original's
  own reasoning and it is the one timer setting that matters to feel.
}

{$MODE DELPHI}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils,
  _FFMPEG_Kit,
  _FFMPEG_Host,
  _902_DecodePlayback.Page;
{$R *.res}

var
  Scene: TDemoScene;
  Code: Integer;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Scene := TPlayScene.Create;
  Code := Run_Page(Scene, 20);
  Scene.Free;
  Halt(Code);
end.
