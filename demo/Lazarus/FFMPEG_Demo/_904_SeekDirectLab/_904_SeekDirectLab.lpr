program _904_SeekDirectLab;

{
  904  seek index  /  adaptive page  -  Lazarus / FPC build
  =========================================================

  Port of S:\FFMPEG_Demo\_904_SeekIndexFMX (Delphi 13 / FMX).

  The original had a form with one TPaintBox, one 30 ms timer and a scene unit
  that drew the page from the size it was given.  This build keeps that shape but
  takes the window, the GL surface and the timer from ..\Common\_FFMPEG_Host.pas,
  so there is one window implementation for the whole family of labs instead of
  five.  Everything that is this demo lives in _904_SeekDirect.Page.pas.

  Run it with no argument to certify <exe>_data.mp4 beside the executable.
}

{$MODE DELPHI}{$H+}

uses
  Interfaces, Forms, LCLType,
  _FFMPEG_Host, _904_SeekDirect.Page;
{$R *.res}

var
  Scene: TSeekDirectScene;

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := '904  seek index  /  adaptive page';
  Scene := TSeekDirectScene.Create;
  try
      { 30 ms is the original's timer: fast enough that a scan slice and a seek
        slice look continuous, slow enough that the interface keeps painting. }
      Run_Page(Scene, 30);
  finally
      Scene.Free;
  end;
end.
