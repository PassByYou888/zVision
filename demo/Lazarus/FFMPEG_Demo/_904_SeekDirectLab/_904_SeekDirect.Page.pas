unit _904_SeekDirect.Page;

{
  THE PAGE  (adaptive, drawn straight into the surface)
  ====================================================

  Port of S:\FFMPEG_Demo\_904_SeekIndexFMX\_904_SeekIndexFMX.Scene.pas and
  .Frm.pas, merged into one TDemoScene because this port has a shared host:
  the window, the GL surface and the timer live in ..\Common\_FFMPEG_Host.pas,
  and everything that is this demo - the layout, the slides of measurement, the
  key map, the media switches - lives here.

  WHAT MAKES 904 DIFFERENT FROM 903
  ---------------------------------
  903 drew the page into a 1600 x 900 raster and stretched that raster into the
  window, so every repaint paid for a page render plus a blit, and every click
  had to translate window coordinates back through the stretch factor.  This
  page is laid out from the size it is given: every rectangle comes from W and H
  through Layout() and the S() scale, so resizing re-lays the page out instead
  of scaling a picture of it, and a click is hit tested in the same coordinates
  the page was drawn in - there is no scale factor to get wrong.

  THE CLOCK
  ---------
  The scan and the certification are advanced in slices from the host's timer:
  ten frames of scan, or one seek, per tick, inside a 30 ms budget.  Seven
  seconds of measurement then costs the interface nothing visible - the progress
  bar really moves, the tiles fill in as they are decoded, and the window keeps
  resizing and repainting while it works.  A worker thread would have bought the
  same responsiveness with a lock around every table; slicing needs none and
  cannot deadlock with the paint that is reading the same tables.

  An unattended run does not use the timer: it calls the blocking Run_All, so a
  run whose numbers are graded cannot depend on how often the desktop ticked.

  THUMBNAILS
  ----------
  The original converted each TMRaster into an FMX TBitmap and cached it, because
  its presenter only took a bitmap.  TDrawEngine.DrawPicture takes the raster, so
  the conversion and its cache are simply gone: the page draws FLab.Thumb(frame)
  where it stands.

  UNATTENDED (switches this page reads itself, as the host leaves them alone)
  --------------------------------------------------------------------------
    --media=<file>     the clip to certify; a relative name is taken from the exe
    --step=N           certify every Nth frame (default 1)
    --sel=N            which frame the still should show
    --page=auto|help|busy   which page a still should photograph
    --help             same as --page=help
    --busy             same as --page=busy

  With no argument at all the window opens on <exe>_data.mp4 beside the exe.
}

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, Math, Dialogs,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  _FFMPEG_Kit, _904_SeekDirect.Engine;

const
  PAGE_W = 1600;
  PAGE_H = 900;
  THUMB_W = 192;
  THUMB_H = 108;
  SHEET_CELLS = 12;
  SHEET_COLS = 4;
  { Frames per tick for the scan.  Above ~16 the interface starts to stutter,
    below ~6 the bar crawls; 10 keeps a 300 frame scan under two seconds in
    slices while each tick stays around 15 ms of work. }
  SCAN_SLICE = 10;
  { Seeks per tick.  One seek measures about 9 ms here, so six keep a tick inside
    its budget; the clock cannot beat the present path anyway (see
    TICK_BUDGET_MS), so doing one seek per tick turned a three hundred frame clip
    into forty seconds of waiting. }
  CERT_SLICE = 6;
  { Wall clock a single clock tick may spend on measurement before it has to let
    the interface paint again.

    Measured on this machine: the page itself draws in 2 ms, but one live paint
    costs about 125 ms, almost all of it in the GL present - the adapter here is
    a software rasteriser, so the process saturates one core and the window can
    present about eight times a second whatever the timer interval says.  A tick
    therefore gets far less clock than a 30 ms budget suggests; the budget is set
    to match what a tick can actually use rather than to look thrifty. }
  TICK_BUDGET_MS = 50;

type
  { What the page is doing right now, so the header and the panels agree. }
  TPageMode = (pmLoading, pmLive, pmEmpty, pmHelp);

  TSeekDirectScene = class(TDemoScene)
  private
    FLab: TPB_Lab;
    FSel: Integer;
    FHover_Cell: Integer;
    FHover_Time: Boolean;
    { Last pointer position in page coordinates.  The timeline draws its hover
      column where the pointer really is; a column drawn at a fixed frame would
      be a picture of a hover that is not happening. }
    FMouse_X: Single;
    FMouse_Y: Single;
    FMode: TPageMode;
    FSource_Text: string;
    FNote: string;
    FScale: Single;

    FMedia: string;
    FStep: Integer;
    FSel_Request: Integer;
    FPage_Request: string;
    FHelp_On: Boolean;
    FBusy_Still: Boolean;
    FSave_Request: Boolean;
    FFailures: Integer;

    FStarted: Boolean;
    FPending: Boolean;
    FDone: Boolean;
    FAutoRan: Boolean;
    { Microseconds the last full page took to draw, and a smoothed average.  The
      clock slays this page: every tick repaints, so the slice rate is decided by
      the paint, not by the measurement.  Reported in the state line instead of
      being guessed at. }
    FLast_Paint_Us: Int64;
    FAvg_Paint_Us: Int64;
    { Clock ticks seen since start.  Two state lines a known distance apart give
      the real tick rate, which is what decides how long a sliced run takes - the
      nominal timer interval says nothing about it. }
    FTick_Count: Integer;

    FHeader, FFooter: TDERect;
    FLayout_W, FLayout_H: Single;
    FIndex, FSLCard, FSheet, FTime, FLog, FCert, FGop: TDERect;
    FBars: TDERect;
    FCell: array [0 .. SHEET_CELLS - 1] of TDERect;
    FCell_Key: array [0 .. SHEET_CELLS - 1] of Integer;
    FCell_Count: Integer;

    function S(const V: Single): Single;
    procedure Parse_Switches;
    procedure Note(const SText: string);
    procedure Apply_Layout(const AW, AH: Single);
    procedure Layout(const W, H: Single);
    procedure Open_Media(const APath: string);
    procedure Start_Scan;
    procedure Advance;
    procedure Seal_Run;
    procedure Run_Blocking;
    procedure Count_Failures;
    procedure Select_Frame(AFrame: Integer);
    procedure Step_Frame(ADelta: Integer);
    procedure Step_Key(ADir: Integer);
    procedure Rescan;
    procedure Open_Dialog;
    procedure Save_Now;

    procedure Draw_Card(D: TDrawEngine; const R: TDERect; const ATitle: string;
      AAccent: TDEColor);
    procedure Draw_Header(D: TDrawEngine; const W: Single);
    procedure Draw_Progress(D: TDrawEngine);
    procedure Draw_Footer(D: TDrawEngine);
    procedure Draw_Index(D: TDrawEngine; const R: TDERect);
    procedure Draw_Selected(D: TDrawEngine; const R: TDERect);
    procedure Draw_Sheet(D: TDrawEngine; const R: TDERect);
    procedure Draw_Timeline(D: TDrawEngine; const R: TDERect);
    procedure Draw_Log(D: TDrawEngine; const R: TDERect);
    procedure Draw_Cert(D: TDrawEngine; const R: TDERect);
    procedure Draw_Gop(D: TDrawEngine; const R: TDERect);
    procedure Draw_Empty(D: TDrawEngine);
    procedure Draw_Guide(D: TDrawEngine; const W, H: Single);
  public
    constructor Create;
    destructor Destroy; override;

    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Report(const ALog: TStrings); override;
    procedure Tick; override;
    function MouseMove(const X, Y: Single): Boolean; override;
    function MouseDown(const X, Y: Single): Boolean; override;
    function MouseWheel(const ADelta: Integer): Boolean; override;
    function KeyDown(var AKey: Word): Boolean; override;
    function Snapshot: string; override;
    function TakeSaveRequest: Boolean; override;
    procedure SetAutoMode(const AValue: Boolean); override;
    procedure SetSurface(const AW, AH: Integer); override;
    procedure LogUi(const AText: string); override;

    function Hit_Cell(X, Y: Single): Integer;
    function Hit_Timeline(X, Y: Single): Integer;

    property Lab: TPB_Lab read FLab;
    property Mode: TPageMode read FMode write FMode;
  end;

implementation

function Clamp_I(const V, Lo, Hi: Integer): Integer;
begin
  if V < Lo then
      Result := Lo
  else if V > Hi then
      Result := Hi
  else
      Result := V;
end;

function PB_K(const V: Int64): string;
begin
  Result := FormatFloat('#,##0', V);
end;

{ The trap this helper exists for: an argument list evaluates every argument
  before the call, so IfThen(A = nil, 0, A.Count) still dereferences A.  A plain
  if does not. }
function If_S(const ACond: Boolean; const A, B: string): string;
begin
  if ACond then
      Result := A
  else
      Result := B;
end;

function PB_INK: TDEColor;
begin
  Result := C(0.95, 0.97, 1.00, 1);
end;

function PB_DIM: TDEColor;
begin
  Result := C(0.58, 0.66, 0.77, 1);
end;

function PB_FAINT: TDEColor;
begin
  Result := C(0.38, 0.45, 0.55, 1);
end;

function PB_TEAL: TDEColor;
begin
  Result := C(0.35, 0.85, 0.80, 1);
end;

function PB_AMBER: TDEColor;
begin
  Result := C(1.00, 0.72, 0.30, 1);
end;

function PB_GREEN: TDEColor;
begin
  Result := C(0.45, 0.88, 0.55, 1);
end;

function PB_RED: TDEColor;
begin
  Result := C(1.00, 0.42, 0.40, 1);
end;

{ Z.DrawEngine carries DrawDotLine(p1, p2, colour, width) and no box form, so a
  dashed placeholder cell draws its four sides by hand. }
procedure Dot_Box(D: TDrawEngine; const R: TDERect; const AColor: TDEColor;
  const AWidth: Single);
begin
  D.DrawDotLine(Vec2(R[0, 0], R[0, 1]), Vec2(R[1, 0], R[0, 1]), AColor, AWidth);
  D.DrawDotLine(Vec2(R[1, 0], R[0, 1]), Vec2(R[1, 0], R[1, 1]), AColor, AWidth);
  D.DrawDotLine(Vec2(R[1, 0], R[1, 1]), Vec2(R[0, 0], R[1, 1]), AColor, AWidth);
  D.DrawDotLine(Vec2(R[0, 0], R[1, 1]), Vec2(R[0, 0], R[0, 1]), AColor, AWidth);
end;

{ ------------------------------------------------------------- the scene }

constructor TSeekDirectScene.Create;
var
  M: TDemoMeta;
begin
  M.FileBase := '_904_SeekDirectLab';
  M.Title := '904  seek index  /  adaptive page';
  M.Subtitle := 'Seek to any frame, land on that frame';
  M.Description := 'Random access certification of a clip, measured in slices.';
  inherited Create(M);

  { A fixed experiment: the live clock must not change what is drawn. }
  PhaseCount := 0;

  FSel := 0;
  FHover_Cell := -1;
  FMode := pmLoading;
  FScale := 1;
  FStep := 1;
  FFailures := 0;
  Parse_Switches;
  FPending := True;
end;

destructor TSeekDirectScene.Destroy;
begin
  if FLab <> nil then
      FreeAndNil(FLab);
  inherited Destroy;
end;

{ --media / --step / --sel / --page / --help / --busy.  The host deliberately
  leaves every switch it does not own to the page, because these are page state
  and not window state. }
procedure TSeekDirectScene.Parse_Switches;
var
  I, P: Integer;
  Sw, Name, Value: string;
begin
  FMedia := '';
  FSel_Request := -1;
  FPage_Request := '';

  for I := 1 to ParamCount do
    begin
      Sw := ParamStr(I);
      P := Pos('=', Sw);
      if P > 0 then
        begin
          Name := LowerCase(Copy(Sw, 1, P - 1));
          Value := Copy(Sw, P + 1, MaxInt);
          if Name = '--media' then
              FMedia := Value
          else if Name = '--step' then
              FStep := Max(1, StrToIntDef(Value, 1))
          else if Name = '--sel' then
              FSel_Request := StrToIntDef(Value, -1)
          else if Name = '--page' then
              FPage_Request := LowerCase(Value);
        end
      else if SameText(Sw, '--help') then
          FPage_Request := 'help'
      else if SameText(Sw, '--busy') then
          FPage_Request := 'busy';
    end;

  if FPage_Request = 'help' then
      FHelp_On := True;
  FBusy_Still := (FPage_Request = 'busy');

  { One fixture, one name, one folder: <exe>_data.mp4 beside the executable.  A
    relative --media is resolved against the exe folder, never against the
    current directory, so a demo dragged anywhere still finds its clip. }
  if FMedia = '' then
      FMedia := ArtifactPath('_data.mp4')
  else if ExtractFileDrive(FMedia) = '' then
      FMedia := ExeFolder + FMedia;
end;

function TSeekDirectScene.S(const V: Single): Single;
begin
  Result := V * FScale;
end;

procedure TSeekDirectScene.Note(const SText: string);
begin
  FNote := SText;
end;

procedure TSeekDirectScene.SetAutoMode(const AValue: Boolean);
begin
  inherited SetAutoMode(AValue);
  { The host sets this before the first render of an unattended run, which is
    the signal to measure now instead of waiting for a clock. }
  if AValue then
      FAutoRan := False;
end;

{ A resize is known before the repaint that follows it, and the page re-lays out
  at once: the rectangles a click is hit tested against must belong to the
  surface the pointer is on, not to the last one that was painted. }
procedure TSeekDirectScene.SetSurface(const AW, AH: Integer);
begin
  if (AW < 8) or (AH < 8) then
      Exit;
  if (AW = FLayout_W) and (AH = FLayout_H) then
      Exit;
  Apply_Layout(AW, AH);
end;

{ --------------------------------------------------------------- media }

procedure TSeekDirectScene.Open_Media(const APath: string);
begin
  if FLab <> nil then
      FreeAndNil(FLab);
  FMedia := APath;
  FLab := TPB_Lab.Create(FMedia);
  { The name, never the path: a page that prints C:\... cannot be moved, and the
    path is no part of what the page is telling you. }
  FSource_Text := ExtractFileName(FMedia);
  if FBusy_Still then
    begin
      { --page=busy photographs the page a launch shows before the measurement
        has started, so the lab must not be holding an open reader while the
        still is drawn. }
      FreeAndNil(FLab);
      FMode := pmLoading;
      FStarted := True;
      FDone := False;
      Exit;
    end;
  if not FLab.Open then
    begin
      FSource_Text := FLab.Source;
      FMode := pmEmpty;
      Note(FLab.Error_Text);
      FStarted := True;
      FDone := True;
      Exit;
    end;
  FSource_Text := FLab.Source_Line;
  FMode := pmLoading;
  Note('');
  FHelp_On := False;
  Start_Scan;
end;

{ The scan is opened, not run: the slices in Tick (or Run_All in an unattended
  run) do the work. }
procedure TSeekDirectScene.Start_Scan;
begin
  FStarted := True;
  FDone := False;
  FMode := pmLoading;
  if FLab = nil then
      Exit;
  FLab.Scan_Begin(THUMB_W, THUMB_H);
end;

procedure TSeekDirectScene.Advance;
var
  SW: Int64;
  Ended: Boolean;
begin
  if (FLab = nil) or FDone then
      Exit;
  SW := Pb_Us_Now;
  case FLab.Stage of
    pbScanning:
      begin
        repeat
          Ended := FLab.Scan_Slice(SCAN_SLICE);
        until Ended or ((Pb_Us_Now - SW) div 1000 >= TICK_BUDGET_MS);
        if Ended and (FLab.Stage <> pbFailed) then
          begin
            FMode := pmLoading;
            FLab.Certify_Begin(FStep);
          end;
      end;
    pbCertifying:
      begin
        repeat
          Ended := FLab.Certify_Slice(CERT_SLICE);
        until Ended or ((Pb_Us_Now - SW) div 1000 >= TICK_BUDGET_MS);
        if Ended then
            Seal_Run;
      end;
  end;
  if FLab.Stage = pbFailed then
    begin
      if FLab.Frame_Count = 0 then
          FMode := pmEmpty
      else
          FMode := pmLive;
      Note(FLab.Error_Text);
      Count_Failures;
      FDone := True;
    end;
end;

{ The last thing that happens to a finished run: the verdict goes in the header
  and the page starts showing the live panels. }
procedure TSeekDirectScene.Seal_Run;
begin
  FLab.Sealed;
  FMode := pmLive;
  Note(Format('%d frames, %d seeks tested - %s',
    [FLab.Frame_Count, FLab.Certified,
    If_S(FLab.Stage = pbDone, 'all landed', 'MISMATCH, see the table')]));
  FSource_Text := FLab.Source_Line;
  { A rescan can find fewer frames than the previous one, and a selection past
    the new end would index outside the table on the next paint. }
  FSel := Clamp_I(FSel, 0, Max(0, FLab.Frame_Count - 1));
  Count_Failures;
  FDone := True;
end;

{ The unattended path.  Deliberately blocking: nobody is waiting for a paint,
  and a run whose result depends on timer ticks would be a run whose result
  depends on the desktop. }
procedure TSeekDirectScene.Run_Blocking;
begin
  if FLab <> nil then
      FreeAndNil(FLab);
  FLab := TPB_Lab.Create(FMedia);
  FLab.Run_All(FStep, THUMB_W, THUMB_H);
  { The clip is open now, so the "waiting to open" flag is no longer true and
    must not be reported as if it were. }
  FPending := False;
  FStarted := True;
  FDone := True;

  if FLab.Frame_Count <= 0 then
    begin
      FSource_Text := FLab.Source;
      FMode := pmEmpty;
      Note(FLab.Error_Text);
    end
  else
    begin
      FSource_Text := FLab.Source_Line;
      FMode := pmLive;
      Note(Format('%d frames, %d seeks tested - %s',
        [FLab.Frame_Count, FLab.Certified,
        If_S(FLab.Stage = pbDone, 'all landed', 'MISMATCH, see the table')]));
    end;

  if FSel_Request >= 0 then
      FSel := Clamp_I(FSel_Request, 0, Max(0, FLab.Frame_Count - 1));

  if FHelp_On or (FPage_Request = 'help') then
      FMode := pmHelp;

  Count_Failures;
end;

procedure TSeekDirectScene.Count_Failures;
begin
  FFailures := 0;
  if FLab = nil then
    begin
      Inc(FFailures);
      Exit;
    end;
  if FLab.Stage <> pbDone then
      Inc(FFailures);
  if FLab.Frame_Count <= 0 then
      Inc(FFailures);
  if FLab.Matched <> FLab.Certified then
      Inc(FFailures);
  if FLab.Thumbs_Kept and (FLab.Thumb(0) = nil) then
      Inc(FFailures);
end;

{ ------------------------------------------------------------- selection }

procedure TSeekDirectScene.Select_Frame(AFrame: Integer);
begin
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
      Exit;
  FSel := Clamp_I(AFrame, 0, FLab.Frame_Count - 1);
end;

procedure TSeekDirectScene.Step_Frame(ADelta: Integer);
begin
  Select_Frame(FSel + ADelta);
end;

procedure TSeekDirectScene.Step_Key(ADir: Integer);
var
  I, Best: Integer;
begin
  if FLab = nil then
      Exit;
  Best := FSel;
  if ADir > 0 then
    begin
      for I := 0 to FLab.Key_Count - 1 do
        if FLab.Key_Frame(I) > FSel then
          begin
            Best := FLab.Key_Frame(I);
            Break;
          end;
    end
  else
    begin
      for I := 0 to FLab.Key_Count - 1 do
        if FLab.Key_Frame(I) < FSel then
            Best := FLab.Key_Frame(I);
    end;
  Select_Frame(Best);
end;

procedure TSeekDirectScene.Rescan;
begin
  Open_Media(FMedia);
end;

{ The footer promises 'O open', so it must open something.  The picker starts in
  the exe's own folder - the one place a demo is allowed to look - and the clip
  it returns is treated exactly like one named on the command line.
  It is refused in an unattended session: a modal dialog there would wait for a
  click that no script can give. }
procedure TSeekDirectScene.Open_Dialog;
var
  Dlg: TOpenDialog;
begin
  if AutoMode then
    begin
      Note('the file picker is off in an unattended run - use --media=<file>');
      Exit;
    end;
  Dlg := TOpenDialog.Create(nil);
  try
      Dlg.Title := 'Open a clip to certify';
      Dlg.Filter := 'Video files|*.mp4;*.mov;*.mkv;*.avi;*.m4v;*.ts|All files|*.*';
      Dlg.InitialDir := ExeFolder;
      Dlg.Options := Dlg.Options + [ofFileMustExist];
      if Dlg.Execute then
          Open_Media(Dlg.FileName);
  finally
      Dlg.Free;
  end;
end;

{ 'S' asks the host for a PNG of the page it drew.  The request is a flag rather
  than a file write here: the page never learns a path, and the still goes
  through the same renderer at the authoring size, so it cannot differ from the
  live frame in layout - only in size. }
procedure TSeekDirectScene.Save_Now;
begin
  FSave_Request := True;
  Note('wrote ' + ExtractFileName(ArtifactPath('_screen.png')));
end;

function TSeekDirectScene.TakeSaveRequest: Boolean;
begin
  Result := FSave_Request;
  FSave_Request := False;
end;

{ ------------------------------------------------------------- the verbs }

procedure TSeekDirectScene.Tick;
begin
  Inc(FTick_Count);
  if FPending then
    begin
      FPending := False;
      Open_Media(FMedia);
      Exit;
    end;
  if AutoMode then
      Exit;
  Advance;
end;

function TSeekDirectScene.MouseMove(const X, Y: Single): Boolean;
var
  Cell: Integer;
  Over_Time: Boolean;
begin
  { A move to a new position counts as seen even when it changes nothing the page
    paints.  The host writes its ui.log line only for events a page accepted, so a
    page that declined unchanged hovers left a scripted session with no readable
    state at all - it spent fifty seconds reading a line from which the clip had
    not been opened yet.  The cost of saying yes is one invalidate, and the
    surface is already repainted thirty-three times a second. }
  Result := (X <> FMouse_X) or (Y <> FMouse_Y);
  FMouse_X := X;
  FMouse_Y := Y;
  if FMode <> pmLive then
      Exit;
  Cell := Hit_Cell(X, Y);
  Over_Time := Hit_Timeline(X, Y) >= 0;
  if (Cell <> FHover_Cell) or (Over_Time <> FHover_Time) then
    begin
      FHover_Cell := Cell;
      FHover_Time := Over_Time;
      Result := True;
    end;
end;

function TSeekDirectScene.MouseDown(const X, Y: Single): Boolean;
var
  F: Integer;
begin
  Result := False;
  FMouse_X := X;
  FMouse_Y := Y;
  if FMode <> pmLive then
      Exit;
  F := Hit_Cell(X, Y);
  if F >= 0 then
    begin
      Select_Frame(F);
      Exit(True);
    end;
  F := Hit_Timeline(X, Y);
  if F >= 0 then
    begin
      Select_Frame(F);
      Result := True;
    end;
end;

function TSeekDirectScene.MouseWheel(const ADelta: Integer): Boolean;
begin
  Result := False;
  if FMode <> pmLive then
      Exit;
  if ADelta > 0 then
      Step_Frame(-1)
  else if ADelta < 0 then
      Step_Frame(1);
  Result := True;
end;

function TSeekDirectScene.KeyDown(var AKey: Word): Boolean;
var
  Ch: Char;
begin
  Result := True;
  Ch := UpCase(Char(AKey));
  case AKey of
    vkF1:
      begin
        FHelp_On := not FHelp_On;
        if FHelp_On then
            FMode := pmHelp
        else if (FLab = nil) or (FLab.Frame_Count <= 0) then
            FMode := pmEmpty
        else
            FMode := pmLive;
      end;
    vkEscape:
      begin
        if FMode <> pmHelp then
            Result := False
        else
          begin
            FHelp_On := False;
            if (FLab = nil) or (FLab.Frame_Count <= 0) then
                FMode := pmEmpty
            else
                FMode := pmLive;
          end;
      end;
    vkLeft:
      if FMode = pmLive then
          Step_Frame(-1);
    vkRight:
      if FMode = pmLive then
          Step_Frame(1);
    vkHome:
      if FMode = pmLive then
          Select_Frame(0);
    vkEnd:
      if (FMode = pmLive) and (FLab <> nil) then
          Select_Frame(FLab.Frame_Count - 1);
  { Letters only for the letter range.  A virtual key code is an ASCII code for
    letters, so UpCase(Char()) alone matches far more than letters: F4 is 115,
    which is 's', so pressing F4 saved the page and consumed the key that closes
    the window - measured, and the reason Alt+F4 did nothing for a while. }
  else if (AKey >= Ord('A')) and (AKey <= Ord('Z')) then
    case Ch of
      'H':
        begin
          FHelp_On := not FHelp_On;
          if FHelp_On then
              FMode := pmHelp
          else if (FLab = nil) or (FLab.Frame_Count <= 0) then
              FMode := pmEmpty
          else
              FMode := pmLive;
        end;
      'R':
        if not FDone or (FMode <> pmLoading) then
            Rescan;
      'O':
        if FMode <> pmHelp then
            Open_Dialog;
      'S':
        Save_Now;
      'N':
        if FMode = pmLive then
            Step_Key(1);
      'P':
        if FMode = pmLive then
            Step_Key(-1);
    else
      Result := False;
    end
  else
    { Anything else - a function key, a modifier on its own - is not the page's.
      Leaving Result True here told the host the page had taken Alt+F4, and the
      window stayed open: measured twice before the reason was found. }
    Result := False;
  end;
end;

function TSeekDirectScene.Snapshot: string;
var
  frames, keys, stage, sel: Integer;
begin
  { Unpacked rather than folded into one Format call: an argument list evaluates
    every branch before the call, so a nil guard inside it does not guard. }
  frames := 0;
  keys := 0;
  stage := -1;
  sel := FSel;
  if FLab <> nil then
    begin
      frames := FLab.Frame_Count;
      keys := FLab.Key_Count;
      stage := Ord(FLab.Stage);
    end;
  Result := Format('mode=%d lab=%d sel=%d frames=%d keys=%d stage=%d ' +
    'help=%d failures=%d scale=%.3f paint_ms=%.1f ticks=%d',
    [Ord(FMode), Ord(FLab <> nil), sel, frames, keys, stage, Ord(FMode = pmHelp),
    FFailures, FScale, FAvg_Paint_Us / 1000, FTick_Count]);
end;

procedure TSeekDirectScene.LogUi(const AText: string);
var
  FS: TFileStream;
  Line: string;
  fn: string;
begin
  if not UiLogEnabled then
      Exit;
  fn := ArtifactPath('_ui.log');
  Line := AText + '  |  ' + Snapshot + #13#10;
  { Appended, not rewritten.  Loading the whole log and saving it back truncates
    the file for the duration of the write, and a script reading exactly then got
    an empty file and then a stale line - it polled for fifty seconds and never
    saw the page load.  One append is also O(1) where the rewrite was O(n) per
    event. }
  try
      if FileExists(fn) then
          FS := TFileStream.Create(fn, fmOpenWrite or fmShareDenyWrite)
      else
          FS := TFileStream.Create(fn, fmCreate or fmShareDenyWrite);
      try
          FS.Seek(0, soEnd);
          if Line <> '' then
              FS.WriteBuffer(Line[1], Length(Line));
      finally
          FS.Free;
      end;
  except
      { A log that cannot be written is not a reason to stop a demo. }
  end;
end;

function TSeekDirectScene.Hit_Cell(X, Y: Single): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to FCell_Count - 1 do
    if (X >= FCell[i][0, 0]) and (X <= FCell[i][1, 0]) and
      (Y >= FCell[i][0, 1]) and (Y <= FCell[i][1, 1]) then
        exit(FCell_Key[i]);
end;

function TSeekDirectScene.Hit_Timeline(X, Y: Single): Integer;
var
  n: Integer;
  Span: Single;
begin
  Result := -1;
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
      Exit;
  if (X < FBars[0, 0]) or (X > FBars[1, 0]) or (Y < FBars[0, 1]) or
    (Y > FBars[1, 1]) then
      Exit;
  n := FLab.Frame_Count;
  Span := FBars[1, 0] - FBars[0, 0];
  Result := Clamp_I(Trunc((X - FBars[0, 0]) / Max(1, Span) * n), 0, n - 1);
end;

{ ------------------------------------------------------------- the page }

procedure TSeekDirectScene.Render(D: TDrawEngine; const Ctx: TDemoContext);
var
  W, H, X: Single;
  Grid_Color: TDEColor;
  T0: Int64;
begin
  W := Ctx.Width;
  H := Ctx.Height;
  if (W < 8) or (H < 8) then
      Exit;
  T0 := Pb_Us_Now;

  { An unattended run measures before it draws; a live window starts measuring
    on the first tick, so the window is on screen while it works. }
  if AutoMode and (not FAutoRan) then
    begin
      FAutoRan := True;
      if FBusy_Still then
        begin
          FSel := 0;
          FMode := pmLoading;
          FSource_Text := ExtractFileName(FMedia);
          FStarted := True;
        end
      else
          Run_Blocking;
    end;

  Apply_Layout(W, H);

  D.ViewOptions := [];
  D.FillBox(RectV2(0, 0, W, H), C(0.043, 0.051, 0.071, 1));

  { The faint grid the original drew across the whole page.  It is what makes
    the page read as a bench rather than as a slideshow. }
  Grid_Color := C(0.062, 0.074, 0.098, 1);
  X := 0;
  while X < W do
    begin
      D.DrawLine(Vec2(X, 0), Vec2(X, H), Grid_Color, 1);
      D.DrawLine(Vec2(0, X * H / W), Vec2(W, X * H / W), Grid_Color, 1);
      X := X + S(40);
    end;

  if (FMode = pmHelp) or FHelp_On then
    begin
      Draw_Guide(D, W, H);
      Exit;
    end;

  Draw_Header(D, W);
  Draw_Index(D, FIndex);
  Draw_Selected(D, FSLCard);
  Draw_Sheet(D, FSheet);
  Draw_Timeline(D, FTime);
  Draw_Log(D, FLog);
  Draw_Cert(D, FCert);
  Draw_Gop(D, FGop);
  Draw_Footer(D);
  if FMode = pmEmpty then
      Draw_Empty(D);

  FLast_Paint_Us := Pb_Us_Now - T0;
  if FAvg_Paint_Us = 0 then
      FAvg_Paint_Us := FLast_Paint_Us
  else
      FAvg_Paint_Us := (FAvg_Paint_Us * 7 + FLast_Paint_Us) div 8;
end;

{ The one place the scale and the rectangles are decided, called both from the
  paint and from SetSurface, so the two can never disagree about which size the
  page is laid out for. }
procedure TSeekDirectScene.Apply_Layout(const AW, AH: Single);
begin
  if (AW < 8) or (AH < 8) then
      Exit;
  FScale := Min(AW / 1500, AH / 860);
  if FScale < 0.62 then
      FScale := 0.62
  else if FScale > 1.5 then
      FScale := 1.5;
  FLayout_W := AW;
  FLayout_H := AH;
  Layout(AW, AH);
end;

procedure TSeekDirectScene.Layout(const W, H: Single);
var
  Pad, Gap, Head_H, Foot_H, Top, Bot, Body, Cols,
    LW, MW, RW, X0, X1, X2, X3, X4, X5: Single;
begin
  Pad := S(14);
  Gap := S(10);
  Head_H := S(92);
  Foot_H := S(30);
  Top := Head_H + S(6);
  Bot := H - Foot_H - S(8);
  Body := Max(S(240), Bot - Top);

  FHeader := RectV2(0, 0, W, Head_H);
  FFooter := RectV2(Pad, Bot + S(4), W - Pad, H - S(6));

  Cols := Max(S(600), W - 2 * Pad - 2 * Gap);
  LW := Cols * 0.255;
  MW := Cols * 0.455;
  RW := Cols - LW - MW;

  X0 := Pad;
  X1 := X0 + LW;
  X2 := X1 + Gap;
  X3 := X2 + MW;
  X4 := X3 + Gap;
  X5 := X4 + RW;

  FIndex := RectV2(X0, Top, X1, Top + Body * 0.56);
  FSLCard := RectV2(X0, FIndex[1, 1] + Gap, X1, Top + Body);
  FSheet := RectV2(X2, Top, X3, Top + Body * 0.50);
  FTime := RectV2(X2, FSheet[1, 1] + Gap, X3, Top + Body * 0.70);
  FLog := RectV2(X2, FTime[1, 1] + Gap, X3, Top + Body);
  FCert := RectV2(X4, Top, X5, Top + Body * 0.58);
  FGop := RectV2(X4, FCert[1, 1] + Gap, X5, Top + Body);
end;

procedure TSeekDirectScene.Draw_Card(D: TDrawEngine; const R: TDERect;
  const ATitle: string; AAccent: TDEColor);
begin
  D.FillBox(R, C(0.082, 0.098, 0.130, 1));
  D.FillBox(RectV2(R[0, 0], R[0, 1], R[1, 0], R[0, 1] + Max(2, S(3))), AAccent);
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(11), R[1, 0] - R[0, 0] - S(24),
    ATitle, S(10), C(0.55, 0.63, 0.74, 1));
end;

procedure TSeekDirectScene.Draw_Header(D: TDrawEngine; const W: Single);
var
  Ok: Boolean;
  Verdict: string;
  Done, Total: Integer;
begin
  TextAt(D, S(14), S(12), W * 0.6, 'RANDOM ACCESS  /  SEEK CERTIFICATION',
    S(11), PB_TEAL);
  TextAt(D, S(14), S(28), W * 0.72, 'Seek to any frame, land on that frame',
    S(26), PB_INK);

  if FMode = pmLoading then
    begin
      Done := 0;
      Total := 0;
      if FLab <> nil then
        begin
          Done := FLab.Progress_Done;
          Total := FLab.Progress_Total;
        end;
      if (FLab <> nil) and (FLab.Stage = pbCertifying) then
          Verdict := Format('seeking  %d / %d', [Done, Total])
      else if Total > 0 then
          Verdict := Format('scanning  %d / %d', [Done, Total])
      else
          Verdict := 'opening the clip';
      TextAt(D, W * 0.52, S(30), W - W * 0.52 - S(16), Verdict, S(13), PB_AMBER);
    end
  else if FLab <> nil then
    begin
      Ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
      if Ok then
        begin
          TextAt(D, W * 0.5, S(30), W - W * 0.5 - S(16), 'EVERY SEEK LANDED ON ITS FRAME',
            S(12), PB_GREEN);
          TextAt(D, W * 0.5, S(50), W - W * 0.5 - S(16),
            Format('%d / %d tested', [FLab.Matched, FLab.Certified]), S(11), PB_DIM);
        end
      else
          TextAt(D, W * 0.5, S(30), W - W * 0.5 - S(16),
            Format('%d MISMATCH', [FLab.Certified - FLab.Matched]), S(13), PB_RED);
    end;

  if FNote <> '' then
      TextAt(D, S(14), S(72), W - S(30), FNote, S(11), PB_TEAL)
  else
      TextAt(D, S(14), S(72), W - S(30), FSource_Text, S(11), PB_FAINT);

  D.DrawLine(Vec2(S(14), S(92)), Vec2(W - S(14), S(92)), C(0.14, 0.18, 0.24, 1), 1);
  Draw_Progress(D);
end;

{ The bar under the header exists only while there is work left.  It is fed from
  the lab's own counters, so it cannot tick when nothing is being done. }
procedure TSeekDirectScene.Draw_Progress(D: TDrawEngine);
var
  R: TDERect;
  Frac: Single;
begin
  if (FMode <> pmLoading) or (FLab = nil) then
      Exit;
  if FLab.Progress_Total <= 0 then
      Exit;
  Frac := FLab.Progress_Done / FLab.Progress_Total;
  if Frac < 0 then
      Frac := 0
  else if Frac > 1 then
      Frac := 1;
  R := RectV2(S(14), S(96), FHeader[1, 0] - S(14), S(100));
  D.FillBox(R, C(0.10, 0.12, 0.16, 1));
  D.FillBox(RectV2(R[0, 0], R[0, 1], R[0, 0] + (R[1, 0] - R[0, 0]) * Frac,
    R[1, 1]), PB_TEAL);
end;

procedure TSeekDirectScene.Draw_Footer(D: TDrawEngine);
begin
  D.FillBox(FFooter, C(0.066, 0.080, 0.104, 1));
  TextAt(D, FFooter[0, 0] + S(10), FFooter[0, 1] + S(4),
    FFooter[1, 0] - FFooter[0, 0] - S(20),
    'click a tile or the timeline  |  LEFT / RIGHT or wheel: one frame  |  ' +
    'N / P: one keyframe  |  HOME / END  |  O open   R rescan   S save  |  F1 guide',
    S(9.5), C(0.62, 0.70, 0.81, 1));
end;

procedure TSeekDirectScene.Draw_Index(D: TDrawEngine; const R: TDERect);
var
  i, K, Rows, Y, Gop, Sel_Key: Integer;
  Key_Frame: Integer;
  Rec: TPB_Frame_Rec;
begin
  Draw_Card(D, R, 'KEYFRAME INDEX', PB_AMBER);
  if FLab = nil then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(46), R[1, 0] - R[0, 0] - S(24),
        'fills as keyframes are found', S(10), PB_FAINT);
      Exit;
    end;
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - R[0, 0] - S(24),
    'the frames a seek can land on', S(9), PB_FAINT);

  K := FLab.Key_Count;
  Rows := Trunc((R[1, 1] - R[0, 1] - S(58)) / S(21));
  Rows := Clamp_I(Rows, 1, 14);
  Sel_Key := 0;
  for i := 0 to K - 1 do
    if FLab.Key_Frame(i) <= FSel then
        Sel_Key := i;

  for i := 0 to Min(K, Rows) - 1 do
    begin
      Key_Frame := FLab.Key_Frame(i);
      Rec := FLab.Frame_Rec(Key_Frame);
      Y := Trunc(R[0, 1] + S(46) + i * S(21));
      if i = Sel_Key then
          D.FillBox(RectV2(R[0, 0] + S(6), Y - S(2), R[1, 0] - S(6), Y + S(19)),
            C(0.14, 0.18, 0.24, 1));
      TextAt(D, R[0, 0] + S(16), Y, S(20), Format('%.2d', [i + 1]), S(9), PB_FAINT);
      TextAt(D, R[0, 0] + S(44), Y - S(1), S(96),
        FormatFloat('0.000', Rec.Time) + ' s', S(11), PB_INK);
      TextAt(D, R[0, 0] + S(150), Y - S(1), S(82),
        Format('f %d', [Key_Frame]), S(11), PB_DIM);
      if i + 1 < K then
          Gop := FLab.Key_Frame(i + 1) - Key_Frame
      else
          Gop := FLab.Frame_Count - Key_Frame;
      TextAt(D, R[0, 0] + S(244), Y - S(1), S(48),
        Format('+%d', [Gop]), S(11), PB_FAINT);
      TextAt(D, R[0, 0] + S(306), Y - S(1), S(24), 'I', S(11), PB_AMBER);
    end;

  if K > Rows then
      TextAt(D, R[0, 0] + S(14), R[1, 1] - S(38), R[1, 0] - R[0, 0] - S(24),
        Format('+ %d more', [K - Rows]), S(9), PB_TEAL)
  else if K = 0 then
      TextAt(D, R[0, 0] + S(14), R[1, 1] - S(38), R[1, 0] - R[0, 0] - S(24),
        'no keyframe flagged (yet)', S(10), PB_FAINT);

  TextAt(D, R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - R[0, 0] - S(24),
    Format('%d keyframes in %d frames', [K, FLab.Frame_Count]), S(9), PB_FAINT);
end;

procedure TSeekDirectScene.Draw_Selected(D: TDrawEngine; const R: TDERect);
var
  Rec: TPB_Frame_Rec;
  Si: Integer;
  SRec: TPB_Seek_Rec;
  B: TMRaster;
  Pw, Ph, Dw, Dh, Dx, Dy, X0, Y0, Py: Single;
  Verdict: string;
  Vc: TDEColor;
  Type_Ch: Char;
begin
  Draw_Card(D, R, 'SELECTED FRAME', PB_TEAL);
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(44), R[1, 0] - R[0, 0] - S(24),
        'waiting for the first picture', S(11), PB_FAINT);
      Exit;
    end;

  Rec := FLab.Frame_Rec(FSel);
  X0 := R[0, 0] + S(14);
  Y0 := R[0, 1] + S(40);
  Pw := R[1, 0] - R[0, 0] - S(28);
  Ph := Pw * 9 / 16;

  { The raster the engine is given is drawn directly: no conversion, no cache. }
  B := FLab.Thumb(FSel);
  if (B <> nil) and (B.Width > 0) and (B.Height > 0) then
    begin
      if B.Width / Max(1, B.Height) > Pw / Ph then
        begin
          Dw := Pw;
          Dh := Pw * B.Height / Max(1, B.Width);
        end
      else
        begin
          Dh := Ph;
          Dw := Ph * B.Width / Max(1, B.Height);
        end;
      Dx := X0 + (Pw - Dw) / 2;
      Dy := Y0 + (Ph - Dh) / 2;
      D.DrawPicture(B, RectV2(0, 0, B.Width, B.Height), RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
    end;
  D.DrawBox(RectV2(X0, Y0, X0 + Pw, Y0 + Ph), C(0.24, 0.30, 0.40, 1), Max(1, S(1)));

  Py := Y0 + Ph + S(8);
  case Rec.Pic of
    1: Type_Ch := 'I';
    2: Type_Ch := 'P';
    3: Type_Ch := 'B';
  else
    Type_Ch := '?';
  end;
  TextAt(D, X0, Py, R[1, 0] - X0 - S(14),
    Format('FRAME %d    T %s s    TYPE %s    KEY %s',
    [FSel, FormatFloat('0.000', Rec.Time), Type_Ch, If_S(Rec.Key, 'yes', 'no')]),
    S(11), PB_INK);

  if Rec.Key then
      Vc := PB_AMBER
  else
      Vc := PB_DIM;
  TextAt(D, X0, Py + S(20), R[1, 0] - X0 - S(14), 'LUMA SUM  ' + PB_K(Rec.Luma),
    S(11), Vc);

  Si := FLab.Seek_Index_Of(FSel);
  if Si >= 0 then
    begin
      SRec := FLab.Seek_Rec(Si);
      if SRec.Match then
        begin
          Verdict := Format('SEEK TEST  match  %.1f ms', [SRec.Ms]);
          Vc := PB_GREEN;
        end
      else
        begin
          Verdict := Format('SEEK TEST  MISMATCH  delta %s', [PB_K(SRec.Got - SRec.Want)]);
          Vc := PB_RED;
        end;
    end
  else
    begin
      Verdict := 'SEEK TEST  not tested yet';
      Vc := PB_FAINT;
    end;
  TextAt(D, X0, Py + S(40), R[1, 0] - X0 - S(14), Verdict, S(11), Vc);
end;

procedure TSeekDirectScene.Draw_Sheet(D: TDrawEngine; const R: TDERect);
var
  I, K, Key, Row, Col, Cols, Rows, Thumb_Count: Integer;
  Cw, Ch, Gx, Gy, X0, Y0, Avail_W, Avail_H, Tw, Th, Tx, Ty: Single;
  Cell, Dst: TDERect;
  B: TMRaster;
  Rec: TPB_Frame_Rec;
  Sel_Key: Integer;
begin
  Draw_Card(D, R, 'CONTACT SHEET', PB_TEAL);
  FCell_Count := 0;
  if FLab = nil then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(48), R[1, 0] - R[0, 0] - S(24),
        'the first tiles appear after the first keyframes', S(10), PB_FAINT);
      Exit;
    end;
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - R[0, 0] - S(24),
    'one tile per keyframe, taken from the scan - no second decode', S(9), PB_FAINT);

  K := Min(FLab.Key_Count, SHEET_CELLS);
  Cols := SHEET_COLS;
  if K <= 3 then
      Cols := Max(1, K)
  else if K <= 6 then
      Cols := 3
  else if K <= 8 then
      Cols := 4;
  if Cols < 1 then
      Cols := 1;
  Rows := Max(1, (K + Cols - 1) div Cols);

  Gx := S(10);
  Gy := S(22);
  X0 := R[0, 0] + S(14);
  Y0 := R[0, 1] + S(48);
  Avail_W := (R[1, 0] - S(10)) - X0;
  Avail_H := (R[1, 1] - S(30)) - Y0;

  Cw := (Avail_W - Gx * (Cols - 1)) / Cols;
  Ch := Cw * 9 / 16;
  { If the 16:9 tiles would be taller than the card has room for, the width
    follows the height instead of the tiles being drawn over the footer line. }
  if Ch * Rows + Gy * (Rows - 1) > Avail_H then
    begin
      Ch := Max(S(20), (Avail_H - Gy * (Rows - 1)) / Rows);
      Cw := Ch * 16 / 9;
    end;

  Sel_Key := 0;
  for I := 0 to FLab.Key_Count - 1 do
    if FLab.Key_Frame(I) <= FSel then
        Sel_Key := I;

  for I := 0 to SHEET_CELLS - 1 do
    begin
      Row := I div Cols;
      Col := I mod Cols;
      if Row >= Rows then
          Break;
      Cell := RectV2(X0 + Col * (Cw + Gx), Y0 + Row * (Ch + Gy),
        X0 + Col * (Cw + Gx) + Cw, Y0 + Row * (Ch + Gy) + Ch);
      FCell[I] := Cell;
      FCell_Key[I] := -1;
      D.FillBox(Cell, C(0.055, 0.066, 0.088, 1));

      if I < K then
        begin
          Key := FLab.Key_Frame(I);
          FCell_Key[I] := Key;
          Inc(FCell_Count);
          B := FLab.Thumb(Key);
          if (B <> nil) and (B.Width > 0) and (B.Height > 0) then
            begin
              { The cell is 16:9 and the clip is whatever it is.  Fit the picture
                inside the cell and let the dark cell show through as the bars,
                rather than stretching a 4:3 frame into a 16:9 hole: the tile is
                there to be judged, and a stretched tile judges the layout. }
              if B.Width / B.Height > Cw / Ch then
                begin
                  Tw := Cw;
                  Th := Cw * B.Height / B.Width;
                end
              else
                begin
                  Th := Ch;
                  Tw := Ch * B.Width / B.Height;
                end;
              Tx := Cell[0, 0] + (Cw - Tw) / 2;
              Ty := Cell[0, 1] + (Ch - Th) / 2;
              Dst := RectV2(Tx, Ty, Tx + Tw, Ty + Th);
              D.DrawPicture(B, RectV2(0, 0, B.Width, B.Height), Dst, 1.0);
            end;
          if I = Sel_Key then
              D.DrawBox(Cell, PB_AMBER, Max(2, S(2)))
          else if I = FHover_Cell then
              D.DrawBox(Cell, C(0.55, 0.85, 0.95, 1), Max(2, S(2)))
          else
              D.DrawBox(Cell, C(0.20, 0.25, 0.33, 1), 1);
          Rec := FLab.Frame_Rec(Key);
          TextAt(D, Cell[0, 0], Cell[1, 1] + S(2), Cell[1, 0] - Cell[0, 0],
            Format('%.2d   f %d   %s s', [I + 1, Key, FormatFloat('0.000', Rec.Time)]),
            S(8.5), PB_DIM);
        end
      else
          Dot_Box(D, Cell, C(0.24, 0.29, 0.37, 1), 1);
    end;

  if FLab.Thumbs_Kept then
      Thumb_Count := FLab.Frame_Count
  else
      Thumb_Count := 0;
  TextAt(D, R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - R[0, 0] - S(24),
    Format('%d keyframes  /  selected f %d  /  %d thumbnails',
    [FLab.Key_Count, FSel, Thumb_Count]), S(9), PB_FAINT);
end;

procedure TSeekDirectScene.Draw_Timeline(D: TDrawEngine; const R: TDERect);
var
  I, N: Integer;
  Bx0, Bw, Px, X, Base, Hgt: Single;
  Rec: TPB_Frame_Rec;
begin
  Draw_Card(D, R, 'TIMELINE', PB_TEAL);
  if FLab = nil then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(48), R[1, 0] - R[0, 0] - S(24),
        'the strip draws once the scan knows a frame count', S(10), PB_FAINT);
      Exit;
    end;
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - R[0, 0] - S(130),
    'bar height is picture type; amber is a keyframe', S(9), PB_FAINT);
  TextAt(D, R[1, 0] - S(110), R[0, 1] + S(28), S(14), 'I', S(9), PB_AMBER);
  TextAt(D, R[1, 0] - S(84), R[0, 1] + S(28), S(14), 'P', S(9), PB_DIM);
  TextAt(D, R[1, 0] - S(58), R[0, 1] + S(28), S(14), 'B', S(9), PB_FAINT);

  N := FLab.Frame_Count;
  Bx0 := R[0, 0] + S(14);
  Bw := R[1, 0] - R[0, 0] - S(28);
  Base := R[0, 1] + S(96);
  if Base > R[1, 1] - S(18) then
      Base := R[1, 1] - S(18);
  FBars := RectV2(Bx0, Base - S(46), Bx0 + Bw, Base + S(6));

  D.FillBox(RectV2(Bx0, Base - S(46), Bx0 + Bw, Base), C(0.055, 0.066, 0.088, 1));
  if N > 0 then
    begin
      Px := Bw / N;
      for I := 0 to N - 1 do
        begin
          Rec := FLab.Frame_Rec(I);
          if Rec.Key then
            begin
              Hgt := S(38);
              D.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base),
                PB_AMBER);
            end
          else if Rec.Pic = 3 then
            begin
              Hgt := S(10);
              D.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base),
                C(0.26, 0.32, 0.42, 1));
            end
          else
            begin
              Hgt := S(20);
              D.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base),
                C(0.42, 0.62, 0.62, 1));
            end;
        end;
      if FHover_Time then
        begin
          X := FMouse_X;
          if X < Bx0 then
              X := Bx0
          else if X > Bx0 + Bw then
              X := Bx0 + Bw;
          D.DrawLine(Vec2(X, Base - S(46)), Vec2(X, Base + S(4)),
            C(0.35, 0.55, 0.75, 1), Max(1, S(1)));
        end;
      X := Bx0 + (FSel + 0.5) * Px;
      D.DrawLine(Vec2(X, Base - S(46)), Vec2(X, Base + S(4)), PB_INK, Max(1, S(2)));
      D.FillBox(RectV2(X - S(3), Base - S(50), X + S(3), Base - S(44)), PB_INK);
    end;
  D.DrawLine(Vec2(Bx0, Base), Vec2(Bx0 + Bw, Base), C(0.24, 0.30, 0.40, 1), 1);

  TextAt(D, Bx0, Base + S(4), S(90), '0.000 s', S(8.5), PB_FAINT);
  TextAt(D, Bx0 + Bw - S(90), Base + S(4), S(90),
    FormatFloat('0.000', FLab.Duration) + ' s', S(8.5), PB_FAINT);
  TextAt(D, Bx0 + S(110), Base + S(4), Bw - S(210),
    Format('selected f %d at %s s', [FSel, FormatFloat('0.000', FLab.Frame_Rec(FSel).Time)]),
    S(9.5), PB_INK);
end;

procedure TSeekDirectScene.Draw_Log(D: TDrawEngine; const R: TDERect);
var
  I, N0, J, Rows: Integer;
  Txt: string;
begin
  Draw_Card(D, R, 'RUN LOG', C(0.40, 0.55, 0.75, 1));
  if (FLab = nil) or (FLab.Log_Lines = nil) then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(32), R[1, 0] - R[0, 0] - S(24),
        'the log follows the scan', S(9), PB_FAINT);
      Exit;
    end;
  Rows := Trunc((R[1, 1] - R[0, 1] - S(52)) / S(13));
  Rows := Clamp_I(Rows, 1, 12);
  N0 := Max(0, FLab.Log_Lines.Count - Rows);
  J := 0;
  for I := N0 to FLab.Log_Lines.Count - 1 do
    begin
      Txt := FLab.Log_Lines[I];
      if Length(Txt) > 116 then
          Txt := Copy(Txt, 1, 116);
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(32) + J * S(13),
        R[1, 0] - R[0, 0] - S(24), Txt, S(9), C(0.60, 0.68, 0.78, 1));
      Inc(J);
    end;
end;

procedure TSeekDirectScene.Draw_Cert(D: TDrawEngine; const R: TDERect);
var
  I, Si, N, Rows: Integer;
  SRec: TPB_Seek_Rec;
  Y: Single;
  Ok: Boolean;
  Verdict_C, Row_C: TDEColor;
  Line: string;
begin
  Draw_Card(D, R, 'CERTIFICATION', PB_GREEN);
  if FLab = nil then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(40), R[1, 0] - R[0, 0] - S(28),
        'nothing to certify yet', S(10), PB_FAINT);
      Exit;
    end;

  Ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
  if Ok then
      Verdict_C := PB_GREEN
  else
      Verdict_C := PB_RED;

  { Raster text of size 38 inks about 30 px starting about 15 px below the box
    top, so the numeral at +32 and the caption at +84 keep a clear gap; the
    caption was at +84 in the original and the numeral at +32 for the same
    reason. }
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(32), R[1, 0] - R[0, 0] - S(28),
    Format('%d / %d', [FLab.Matched, FLab.Certified]), S(38), Verdict_C);
  TextAt(D, R[0, 0] + S(14), R[0, 1] + S(84), R[1, 0] - R[0, 0] - S(28),
    'seek requests that returned their own frame', S(9), PB_FAINT);

  Y := R[0, 1] + S(106);
  TextAt(D, R[0, 0] + S(14), Y, S(156), 'MISMATCH', S(8.5), PB_FAINT);
  TextAt(D, R[0, 0] + S(14), Y + S(10), S(156),
    Format('%d', [FLab.Certified - FLab.Matched]), S(13), Verdict_C);
  TextAt(D, R[0, 0] + S(180), Y, R[1, 0] - R[0, 0] - S(194), 'MAX LUMA DELTA',
    S(8.5), PB_FAINT);
  TextAt(D, R[0, 0] + S(180), Y + S(10), R[1, 0] - R[0, 0] - S(194),
    PB_K(FLab.Max_Delta), S(13), PB_INK);

  Y := Y + S(36);
  TextAt(D, R[0, 0] + S(14), Y, S(156), 'AVG SEEK', S(8.5), PB_FAINT);
  TextAt(D, R[0, 0] + S(14), Y + S(10), S(156),
    FormatFloat('0.0', FLab.Avg_Ms) + ' ms', S(13), PB_TEAL);
  TextAt(D, R[0, 0] + S(180), Y, R[1, 0] - R[0, 0] - S(194), 'MIN / MAX', S(8.5), PB_FAINT);
  TextAt(D, R[0, 0] + S(180), Y + S(10), R[1, 0] - R[0, 0] - S(194),
    Format('%s / %s ms', [FormatFloat('0.0', FLab.Min_Ms), FormatFloat('0.0', FLab.Max_Ms)]),
    S(12), PB_DIM);

  Y := Y + S(42);
  D.DrawLine(Vec2(R[0, 0] + S(14), Y), Vec2(R[1, 0] - S(14), Y), C(0.16, 0.20, 0.27, 1), 1);
  Y := Y + S(7);
  TextAt(D, R[0, 0] + S(14), Y, R[1, 0] - R[0, 0] - S(28),
    'FRAME    WANT            GOT             MS     RESULT', S(8.5), PB_FAINT);

  Si := FLab.Seek_Index_Of(FSel);
  if Si < 0 then
      Si := 0;
  Rows := Trunc((R[1, 1] - Y - S(24)) / S(16));
  Rows := Clamp_I(Rows, 1, 10);
  N := Min(Rows, FLab.Certified);
  for I := 0 to N - 1 do
    begin
      if Si + I >= FLab.Certified then
          Break;
      SRec := FLab.Seek_Rec(Si + I);
      if SRec.Match then
          Row_C := PB_DIM
      else
          Row_C := PB_RED;
      Y := Y + S(16);
      Line := Format('f %-5d %-15s %-15s %5.1f  %s',
        [SRec.Target, PB_K(SRec.Want), PB_K(SRec.Got), SRec.Ms,
        If_S(SRec.Match, 'landed', 'OFF')]);
      TextAt(D, R[0, 0] + S(14), Y, R[1, 0] - R[0, 0] - S(28), Line, S(9), Row_C);
    end;
  if FLab.Certified > Si + N then
      TextAt(D, R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - R[0, 0] - S(28),
        Format('+ %d more tested', [FLab.Certified - Si - N]), S(8.5), PB_FAINT)
  else if FLab.Certified = 0 then
      TextAt(D, R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - R[0, 0] - S(28),
        'the certifying pass has not started', S(9), PB_FAINT);
end;

procedure TSeekDirectScene.Draw_Gop(D: TDrawEngine; const R: TDERect);
var
  Y: Single;

  procedure Row(const ALabel, AValue: string; AC: TDEColor);
  begin
    TextAt(D, R[0, 0] + S(14), Y, R[0, 0] + S(180) - R[0, 0] - S(14), ALabel,
      S(8.5), PB_FAINT);
    TextAt(D, R[0, 0] + S(14), Y + S(9), R[1, 0] - R[0, 0] - S(28), AValue,
      S(11.5), AC);
    Y := Y + S(33);
  end;

begin
  Draw_Card(D, R, 'GOP SHAPE', PB_AMBER);
  if FLab = nil then
    begin
      TextAt(D, R[0, 0] + S(14), R[0, 1] + S(38), R[1, 0] - R[0, 0] - S(28),
        'read from the header once the clip is open', S(10), PB_FAINT);
      Exit;
    end;
  Y := R[0, 1] + S(38);

  Row('KEYFRAMES', Format('%d of %d frames', [FLab.Key_Count, FLab.Frame_Count]), PB_AMBER);
  Row('GOP  MIN / AVG / MAX', Format('%d  /  %.1f  /  %d',
    [FLab.GOP_Min, FLab.GOP_Avg, FLab.GOP_Max]), PB_INK);
  Row('DECLARED / SCANNED', Format('%d  /  %d',
    [FLab.Declared_Frames, FLab.Frame_Count]), PB_DIM);
  Row('DURATION  /  FPS', Format('%s s  /  %.2f',
    [FormatFloat('0.000', FLab.Duration), FLab.FPS]), PB_DIM);
  if Y + S(20) < R[1, 1] then
      Row('CODEC  /  FRAME SIZE', Format('%s  /  %dx%d',
        [FLab.Codec_Name, FLab.Frame_W, FLab.Frame_H]), PB_DIM);
  if Y + S(20) < R[1, 1] then
      Row('THUMBNAILS', If_S(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count) + ' kept',
        'not kept'), PB_TEAL);
end;

procedure TSeekDirectScene.Draw_Empty(D: TDrawEngine);
var
  R: TDERect;
begin
  R := RectV2(FSheet[0, 0] - S(40), FSheet[0, 1] + S(60), FCert[1, 0] + S(20),
    FSheet[0, 1] + S(330));
  D.FillBox(R, C(0.070, 0.085, 0.113, 1));
  D.DrawBox(R, PB_AMBER, Max(2, S(2)));
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(20), R[1, 0] - R[0, 0] - S(48),
    'NO CLIP LOADED', S(22), PB_AMBER);
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(60), R[1, 0] - R[0, 0] - S(48),
    'The window is live and every panel is drawn - there is just nothing to certify.',
    S(11), PB_INK);
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(96), R[1, 0] - R[0, 0] - S(48),
    'LOOKED FOR', S(8.5), PB_FAINT);
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(110), R[1, 0] - R[0, 0] - S(48),
    FSource_Text, S(11), PB_DIM);
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(152), R[1, 0] - R[0, 0] - S(48),
    '1    put a clip beside the exe as <exe>_data.mp4', S(13), PB_INK);
  TextAt(D, R[0, 0] + S(24), R[0, 1] + S(180), R[1, 0] - R[0, 0] - S(48),
    '2    or pass --media=<file>, absolute or relative to the exe folder', S(13), PB_INK);
  TextAt(D, R[0, 0] + S(24), R[1, 1] - S(30), R[1, 0] - R[0, 0] - S(48),
    'F1   the full guide', S(11), PB_TEAL);
end;

procedure TSeekDirectScene.Draw_Guide(D: TDrawEngine; const W, H: Single);
var
  R: TDERect;
  YL, YR, XL, XR, WL, WR: Single;

  procedure Ln(const Txt: string; ASize: Single; AC: TDEColor; AGap: Single);
  begin
    TextAt(D, XL, YL, WL, Txt, ASize, AC);
    YL := YL + AGap;
  end;

  procedure LnR(const Txt: string; ASize: Single; AC: TDEColor; AGap: Single);
  begin
    TextAt(D, XR, YR, WR, Txt, ASize, AC);
    YR := YR + AGap;
  end;

begin
  D.FillBox(RectV2(0, 0, W, H), C(0.020, 0.026, 0.038, 1));
  R := RectV2(S(40), S(30), W - S(40), S(30) + S(600));
  D.FillBox(R, C(0.062, 0.076, 0.102, 1));
  D.DrawBox(R, PB_TEAL, Max(2, S(2)));

  TextAt(D, R[0, 0] + S(30), R[0, 1] + S(20), R[1, 0] - R[0, 0] - S(250),
    'HOW TO READ THIS PAGE', S(19), PB_INK);
  TextAt(D, R[1, 0] - S(220), R[0, 1] + S(26), S(190), 'F1 or ESC closes this',
    S(11), PB_TEAL);
  D.DrawLine(Vec2(R[0, 0] + S(30), R[0, 1] + S(60)),
    Vec2(R[1, 0] - S(30), R[0, 1] + S(60)), C(0.16, 0.20, 0.27, 1), 1);

  XL := R[0, 0] + S(30);
  WL := (R[1, 0] - R[0, 0]) * 0.46;
  XR := R[0, 0] + (R[1, 0] - R[0, 0]) * 0.52;
  WR := WL;
  YL := R[0, 1] + S(74);
  YR := YL;

  Ln('WHAT THIS IS', S(12), PB_TEAL, S(22));
  Ln('Every seek here is one question: when the player is asked for frame 47,', S(10), PB_INK, S(15));
  Ln('does it hand back frame 47 - or frame 30, the last keyframe, and hope', S(10), PB_INK, S(15));
  Ln('nobody looks?', S(10), PB_INK, S(15));
  YL := YL + S(6);
  Ln('A seek that returns the wrong picture does not look broken; it shows up', S(10), PB_DIM, S(15));
  Ln('months later as a one frame flash in a render. So the clip is decoded', S(10), PB_DIM, S(15));
  Ln('once, in order, and the luma sum of every frame is kept as truth. Then', S(10), PB_DIM, S(15));
  Ln('every frame is asked for by its own timestamp and compared with it.', S(10), PB_DIM, S(15));
  YL := YL + S(10);

  Ln('HOW TO DRIVE IT', S(12), PB_TEAL, S(22));
  Ln('click a tile or the timeline      select that frame', S(10), PB_INK, S(16));
  Ln('LEFT / RIGHT, or the wheel        one frame', S(10), PB_INK, S(16));
  Ln('N / P                             one keyframe', S(10), PB_INK, S(16));
  Ln('HOME / END                        first / last frame', S(10), PB_INK, S(16));
  Ln('R  S                              rescan, save <exe>_screen.png', S(10), PB_INK, S(16));
  Ln('F1 / ESC                          this panel', S(10), PB_INK, S(16));
  YL := YL + S(10);

  Ln('READING THE VERDICT', S(12), PB_TEAL, S(22));
  Ln('"300 / 300" with MAX LUMA DELTA 0 means every seek came back with the', S(10), PB_DIM, S(15));
  Ln('frame it asked for. A non zero delta means a wrong picture even when the', S(10), PB_DIM, S(15));
  Ln('count looks green: the delta is summed over the luma plane, so one frame', S(10), PB_DIM, S(15));
  Ln('of slip moves it by tens of thousands.', S(10), PB_DIM, S(15));

  LnR('THE SEVEN PANELS', S(12), PB_TEAL, S(22));
  LnR('KEYFRAME INDEX   the frames a seek can land on, and the distance onward', S(9.5), PB_DIM, S(14));
  LnR('SELECTED FRAME   your frame: type, luma, and its own seek verdict', S(9.5), PB_DIM, S(14));
  LnR('CONTACT SHEET    the keyframes as pictures - click one', S(9.5), PB_DIM, S(14));
  LnR('TIMELINE         amber keyframe, tall P, short B; white column is the pick', S(9.5), PB_DIM, S(14));
  LnR('RUN LOG          the lines <exe>_run.log carries', S(9.5), PB_DIM, S(14));
  LnR('CERTIFICATION    how many seeks landed, and the last rows in a table', S(9.5), PB_DIM, S(14));
  LnR('GOP SHAPE        spacing, declared vs scanned frames, codec, fps', S(9.5), PB_DIM, S(14));
  YR := YR + S(10);

  LnR('WHY IT IS THE HARD PART', S(12), PB_TEAL, S(22));
  LnR('Only the first frame of a GOP is stored whole; every frame after it is a', S(10), PB_DIM, S(15));
  LnR('difference. Ask for one of those and the reader must go back to the', S(10), PB_DIM, S(15));
  LnR('keyframe and decode forward, dropping the frames in between. Drop one', S(10), PB_DIM, S(15));
  LnR('too many or one too few and the picture is merely plausible.', S(10), PB_DIM, S(15));
  YR := YR + S(10);

  LnR('THIS BUILD', S(12), PB_TEAL, S(22));
  LnR('Drawn by Z.DrawEngine through Z.DrawEngine.LCL.OpenGL: every rectangle', S(10), PB_FAINT, S(15));
  LnR('comes from the surface size, so resizing re-lays out rather than scaling', S(10), PB_FAINT, S(15));
  LnR('a picture, and a click is hit tested in the coordinates it was drawn in.', S(10), PB_FAINT, S(15));
end;

{ ---------------------------------------------------------------- report }

procedure TSeekDirectScene.Report(const ALog: TStrings);
var
  i: Integer;
begin
  ALog.Add(Format('pb:media=%s step=%d sel=%d mode=%d pending=%d',
    [ExtractFileName(FMedia), FStep, FSel, Ord(FMode), Ord(FPending)]));
  if FLab <> nil then
    begin
      { The lab's own account first: pb:src, pb:scan, pb:seek, pb:state.  The
        page adds no second opinion to those numbers. }
      for i := 0 to FLab.Log_Lines.Count - 1 do
          ALog.Add(FLab.Log_Lines[i]);
      ALog.Add(Format('pb:page frames=%d keys=%d gop=%d/%.1f/%d thumbs=%d',
        [FLab.Frame_Count, FLab.Key_Count, FLab.GOP_Min, FLab.GOP_Avg,
        FLab.GOP_Max, Ord(FLab.Thumbs_Kept)]));
      ALog.Add(Format('pb:cert certified=%d matched=%d max_delta=%d ' +
        'avg_ms=%.2f min_ms=%.2f max_ms=%.2f scan_ms=%d',
        [FLab.Certified, FLab.Matched, FLab.Max_Delta, FLab.Avg_Ms,
        FLab.Min_Ms, FLab.Max_Ms, FLab.Scan_Ms]));
    end
  else
      { --page=busy photographs the page before a slice has run, so there is no
        lab to account for.  Say that, rather than emitting nothing and leaving a
        reader to guess whether the log broke. }
      ALog.Add('pb:state=no lab (page=busy still, nothing scanned)');
  { Geometry, so a scripted session clicks the rectangles the page drew instead
    of rectangles derived from reading this source. }
  ALog.Add(Format('pb:rect index=%.0f,%.0f,%.0f,%.0f sel=%.0f,%.0f,%.0f,%.0f',
    [FIndex[0, 0], FIndex[0, 1], FIndex[1, 0], FIndex[1, 1],
    FSLCard[0, 0], FSLCard[0, 1], FSLCard[1, 0], FSLCard[1, 1]]));
  ALog.Add(Format('pb:rect sheet=%.0f,%.0f,%.0f,%.0f time=%.0f,%.0f,%.0f,%.0f',
    [FSheet[0, 0], FSheet[0, 1], FSheet[1, 0], FSheet[1, 1],
    FTime[0, 0], FTime[0, 1], FTime[1, 0], FTime[1, 1]]));
  ALog.Add(Format('pb:rect log=%.0f,%.0f,%.0f,%.0f cert=%.0f,%.0f,%.0f,%.0f',
    [FLog[0, 0], FLog[0, 1], FLog[1, 0], FLog[1, 1],
    FCert[0, 0], FCert[0, 1], FCert[1, 0], FCert[1, 1]]));
  ALog.Add(Format('pb:rect gop=%.0f,%.0f,%.0f,%.0f bars=%.0f,%.0f,%.0f,%.0f',
    [FGop[0, 0], FGop[0, 1], FGop[1, 0], FGop[1, 1],
    FBars[0, 0], FBars[0, 1], FBars[1, 0], FBars[1, 1]]));
  ALog.Add(Format('pb:scale=%.3f cells=%d measured=%d',
    [FScale, FCell_Count, Ord(FDone and (FLab <> nil))]));
  for i := 0 to FCell_Count - 1 do
      ALog.Add(Format('pb:cell i=%d f=%d rect=%.0f,%.0f,%.0f,%.0f',
        [i, FCell_Key[i], FCell[i][0, 0], FCell[i][0, 1],
        FCell[i][1, 0], FCell[i][1, 1]]));
  ALog.Add(Format('pb:failures=%d', [FFailures]));
end;

end.
