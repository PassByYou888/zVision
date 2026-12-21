program _904_SeekIndexFMX;

{
  SEEK INDEX LAB  (demo 904, FMX)
  ===============================

  The same measurement as _903, on a page that is drawn rather than composed
  from controls, and drawn straight into the window.

  WHAT IT MEASURES
  ----------------
  Ask the reader for frame N by timestamp and see whether frame N comes back.
  Pass 1 decodes the clip in order and keeps the luma sum of every frame as the
  truth, plus a thumbnail per keyframe. Pass 2 seeks to every frame and compares
  the luma sum it got with the sum it should have got. A seek that quietly
  returns the preceding keyframe shows up as a delta of tens of thousands, not
  as a crash.

  WHY FMX AND WHY THIS SHAPE
  --------------------------
  _903 drew the page into an off screen bitmap and then stretched that bitmap
  into the window, which meant every repaint paid for a full page render plus a
  blit, and every click had to translate window coordinates back through the
  stretch factor. Here TDrawEngine draws through TDrawEngineInterface_FMX
  directly into the paint box canvas: one pass, one present, and the hit test
  runs in the same coordinates the page was drawn in.

  The measurement is advanced in slices from the 30 ms timer rather than from a
  worker thread, so the interface keeps resizing and repainting while the seek
  certification runs, and the progress bar shows work that actually happened.

  LIVE
  ----
    click a tile or the timeline      select that frame
    LEFT / RIGHT  or wheel            one frame
    N / P                             one keyframe
    HOME / END                        first / last frame
    O  R  S                           open, rescan, save page.png
    F1 / ESC                          the guide

  UNATTENDED
  ----------
    _904_SeekIndexFMX.exe [--media=<file>] [--step=N] [--sel=N]
                          [--page=auto|help|busy] [--ui]

  With any argument other than --ui the lab runs to completion, the same page is
  rendered into <exe>_screen.png at 1600 x 900 beside the executable, and
  <exe>_run.log is written, then the process exits with the number of failed
  checks.  Without arguments the window opens on <exe>_data.mp4, also beside the
  executable.  No absolute path appears here or in the .dproj.
}

{$R *.res}

uses
  System.SysUtils, System.Classes,
  FMX.Forms,
  _904_SeekIndexFMX.Frm in '_904_SeekIndexFMX.Frm.pas' {SeekFMXForm},
  _904_SeekIndexFMX.Scene in '_904_SeekIndexFMX.Scene.pas',
  _904_SeekIndexFMX.Engine in '_904_SeekIndexFMX.Engine.pas';

{ A window that dies on startup leaves no console to read, so the reason goes
  next to the exe where anybody can find it: <exe>_fatal.txt. }
procedure Log_Fatal(const AWhere, AMsg: string);
var
  SL: TStringList;
  Path: string;
begin
  Path := ChangeFileExt(ParamStr(0), '') + '_fatal.txt';
  SL := TStringList.Create;
  try
    if FileExists(Path) then
        SL.LoadFromFile(Path);
    SL.Add(Format('%s  %s  %s', [FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), AWhere, AMsg]));
    SL.SaveToFile(Path);
  finally
    SL.Free;
  end;
end;

begin
  try
    Application.Initialize;
    Application.CreateForm(TSeekFMXForm, SeekFMXForm);
    { CreateForm only registers the class until the form is really created, so
      the reference is still nil here. Both paths below need a live form - one to
      paint into a window, one to render a still - so it is made real once. }
    if not Application.IsRealCreateFormsCalled then
        Application.RealCreateForms;
    if not SeekFMXForm.Wants_Ui then
      begin
        SeekFMXForm.Run_Capture;
        Halt(SeekFMXForm.Failures);
      end;
    SeekFMXForm.Begin_Live;
    Application.Run;
  except
    on E: Exception do
      begin
        Log_Fatal('fatal', E.ClassName + ': ' + E.Message);
        Halt(3);
      end;
  end;
  { A live window is driven by a human; the exit code belongs to the
    unattended run, which is the only path that can be graded. }
  Halt(0);
end.
