unit _903_SeekIndex.Page;

{
  THE PAGE - 903 seek index lab, Lazarus / FPC port.

  WHAT THIS DEMO IS
  -----------------
  A random access certification bench. The clip is decoded once, in order, and
  every frame's time, keyflag, picture type and luma sum are recorded - that is
  the truth table. Then the file is asked for every frame by that frame's own
  timestamp and the picture that comes back is compared with the truth. The
  count of seeks that returned their own frame is the verdict.

  WHAT CHANGED IN THE PORT
  ------------------------
  1. One page, one window. The Delphi build was a VCL form that painted itself
     through TDrawEngineInterface_VCL, blitted into a TLabSurface control and
     stretched to the window. The port keeps exactly that idea, but the page is
     drawn into a TMRaster by TPortRasterText - the same rasteriser and the same
     text scale every other demo in this set uses - and the raster is presented
     letterboxed into the GL surface. Presenting a 1600x900 page into an
     arbitrary window is therefore one DrawPicture, and a click is one division.

  2. The eight second stall is gone. The original ran the whole lab inside
     OnShow, so a double click produced no window at all for eight seconds,
     which is indistinguishable from a broken program. Here the lab runs in a
     TCompute worker (the project's thread class) while the page that says
     "READING THE CLIP" is already on the glass and keeps counting frames.

  3. The page states its progress with real numbers: frames scanned and seeks
     tested, both published by the worker as plain integers. Only the display
     reads them, and only a caption can be one update stale.

  4. Files keep the suite convention: everything is read from and written to the
     executable's own folder, named after the executable -
     <exe>_data.mp4, <exe>_screen.png, <exe>_run.log, <exe>_ui.log. No absolute
     path is compiled in and none is needed; copy the exe, the clip and the
     ffmpeg DLLs into any folder and it runs.

  COMMAND LINE (page switches; the host parses only its own automation switches)
  ------------------------------------------------------------------------------
    --media=<name>   the clip to certify; a relative name is taken from the exe
                     folder. Default: <exe>_data.mp4 beside the exe.
    --step=<n>       certify every Nth frame, default 1 (every frame)
    --sel=<n>        frame selected at start, default 0
    --help           start with the guide open (F1 does the same live)
    --busy           draw the "reading the clip" page and stop, so that layout
                     can be captured without racing an eight second job
    (host)           --ui-shot [name]  one still, then exit
                     --auto --frame=N  N stills, then exit
                     --ui-log          pointer and key events to <exe>_ui.log

  IN THE WINDOW
  -------------
    click a tile / the timeline   select that frame
    LEFT / RIGHT / wheel          one frame
    N / P                         one keyframe
    HOME / END                    first / last frame
    O  R  S                       open a clip, rescan, save <exe>_screen.png
    F1 / H / ESC                  the guide
}

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.PascalStrings, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  _FFMPEG_Kit,
  _903_SeekIndex.Engine;

const
  { The authoring grid. Every coordinate below is written in this space, which
    is what lets the page be compared with the Delphi original pixel for
    pixel. }
  PAGE_W = 1600;
  PAGE_H = 900;
  { One thumbnail per frame, kept by the scan pass: the contact sheet, the
    selected frame card and the empty slots are all made of these. }
  THUMB_W = 192;
  THUMB_H = 108;
  SHEET_CELLS = 12;
  PB_LOG_SHOWN = 8;

type
  { The worker. It owns nothing: the scene creates the lab and the worker only
    runs it, so there is no hand over of a half filled table between threads. }
  TSeekWorker = class(TCompute)
  private
    FLab: TPB_Lab;
    FStep: Integer;
    FPhase: Integer;
    FSeen: Integer;
    FTested: Integer;
    FDone: Integer;
    FError: string;
    procedure On_Progress(const AStage: string; ADone, ATotal: Integer);
  protected
    procedure Execute; override;
  public
    constructor Create(ALab: TPB_Lab; const AStep: Integer);
    property Phase: Integer read FPhase;
    property Seen: Integer read FSeen;
    property Tested: Integer read FTested;
    property Done: Integer read FDone;
    property Error_Text: string read FError;
  end;

  TSeekScene = class(TDemoScene)
  private
    FLab: TPB_Lab;
    FWorker: TSeekWorker;
    FMediaPath: string;
    FCertStep: Integer;
    FSel: Integer;
    FHelp: Boolean;
    FBusyOnly: Boolean;
    FBusy: Boolean;
    FStarted: Boolean;
    FAutoRan: Boolean;
    FDirty: Boolean;
    FSaveAsked: Boolean;
    FFailures: Integer;
    FNote: string;
    FNoteMs: Int64;
    { The page raster and the engine that fills it. }
    FPage: TMRaster;
    FPageOut: TPortRasterText;
    FPageEng: TDrawEngine;
    { Presentation: the page is placed into the window at one uniform scale, so
      a click divides by the same number the last paint multiplied by. }
    FScale: Single;
    FOffX, FOffY: Single;
    { Contact sheet geometry, kept from the last paint so a click can be routed
      back to the keyframe under the pointer. }
    FCell: array [0 .. SHEET_CELLS - 1] of TDERect;
    FCellKey: array [0 .. SHEET_CELLS - 1] of Integer;
    FCellCount: Integer;
    FTimeRect: TDERect;
    FShotDone: Integer;

    procedure Rebuild_Page;
    procedure Draw_Page(D: TDrawEngine);
    procedure Draw_Footer(D: TDrawEngine);
    procedure Draw_Busy(D: TDrawEngine);
    procedure Draw_Empty(D: TDrawEngine);
    procedure Draw_Help(D: TDrawEngine);
    procedure Draw_Card(D: TDrawEngine; const R: TDERect; const ATitle: string;
      AAccent: TDEColor);
    procedure Draw_Index_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Selected_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Sheet_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Timeline_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Log_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Cert_Card(D: TDrawEngine; const R: TDERect);
    procedure Draw_Gop_Card(D: TDrawEngine; const R: TDERect);

    procedure Note(const S: string);
    procedure Count_Failures;
    procedure Start_Lab;
    procedure Adopt_Lab;
    procedure Run_Blocking;
    function Selected_Key_Ordinal: Integer;
    procedure Select_Frame(AFrame: Integer);
    procedure Step_Frame(ADelta: Integer);
    procedure Step_Key(ADir: Integer);
    procedure Open_Clip;
    procedure Save_Now;
    procedure To_Page(const X, Y: Single; out PX, PY: Single);
  public
    constructor Create;
    destructor Destroy; override;

    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Report(const ALog: TStrings); override;
    procedure Tick; override;
    function MouseDown(const X, Y: Single): Boolean; override;
    function MouseWheel(const ADelta: Integer): Boolean; override;
    function KeyDown(var AKey: Word): Boolean; override;
    function Snapshot: string; override;
    function TakeSaveRequest: Boolean; override;
    procedure LogUi(const AText: string); override;
    property Failures: Integer read FFailures;
  end;

implementation

uses
  { The file picker behind the O key. It is the one place this page wants a
    dialog, and the port's target toolkit is the LCL, so it is declared in the
    implementation and not in the interface: a page that a test harness drives
    never has to construct one. }
  Dialogs;

const
  { Palette, verbatim from the Delphi original so the two pages can be compared
    colour for colour. Written as functions rather than typed constants because
    TDEColor is TVec4, whose components are indexed, not named - a constant
    record literal with field names would not compile here. }
  vkF1 = 112;

function PB_INK: TDEColor;
begin
  Result := C(0.95, 0.97, 1.00, 1);
end;

function PB_DIM: TDEColor;
begin
  Result := C(0.56, 0.64, 0.75, 1);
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

{ ------------------------------------------------------------------ helpers }

function If_S(ACond: Boolean; const AYes, ANo: string): string;
begin
  if ACond then
      Result := AYes
  else
      Result := ANo;
end;

{ Math.IfThen exists, but four pages in this suite have already been bitten by it
  resolving to StrUtils.IfThen with the wrong overload, so it is not used here.
  A conditional that needed a nil guard would also evaluate both branches before
  the call, which is why Snapshot below unpacks the lab into locals instead. }

function Clamp_I(const V, Lo, Hi: Integer): Integer;
begin
  if V < Lo then
      Result := Lo
  else if V > Hi then
      Result := Hi
  else
      Result := V;
end;

{ Thousands separators written out rather than left to FormatFloat: the decimal
  separator in FormatFloat follows the machine's locale, and a log line that
  reads "9.374.669" on one machine cannot be compared with the same line on
  another. }
function PB_K(const V: Int64): string;
var
  neg: Boolean;
  s: string;
  mag: Int64;
  n: Integer;
begin
  neg := V < 0;
  mag := Abs(V);
  s := IntToStr(mag);
  n := Length(s);
  while n > 3 do
    begin
      n := n - 3;
      s := Copy(s, 1, n) + ',' + Copy(s, n + 1, MaxInt);
    end;
  if neg then
      Result := '-' + s
  else
      Result := s;
end;

{ A dashed rectangle, made of four dashed lines: Z.DrawEngine has DrawDotLine
  but no dotted box, and an empty contact sheet slot has to read as "empty"
  rather than as "broken picture". }
procedure Dot_Box(D: TDrawEngine; const R: TDERect; AC: TDEColor);
begin
  D.DrawDotLine(Vec2(R[0, 0], R[0, 1]), Vec2(R[1, 0], R[0, 1]), AC, 1);
  D.DrawDotLine(Vec2(R[1, 0], R[0, 1]), Vec2(R[1, 0], R[1, 1]), AC, 1);
  D.DrawDotLine(Vec2(R[1, 0], R[1, 1]), Vec2(R[0, 0], R[1, 1]), AC, 1);
  D.DrawDotLine(Vec2(R[0, 0], R[1, 1]), Vec2(R[0, 0], R[0, 1]), AC, 1);
end;

function Switch_On(const AName: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 1 to ParamCount do
      if LowerCase(ParamStr(i)) = LowerCase(AName) then
          Exit(True);
end;

{ --name=value, the only form used here: a separate value word would make
  "--media" ambiguous with anything positional. }
function Switch_Value(const AName: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := '';
  for i := 1 to ParamCount do
    begin
      s := ParamStr(i);
      p := Pos('=', s);
      if (p > 0) and (LowerCase(Copy(s, 1, p - 1)) = LowerCase(AName)) then
          Exit(Copy(s, p + 1, MaxInt));
    end;
end;

{ --------------------------------------------------------------- the worker }

constructor TSeekWorker.Create(ALab: TPB_Lab; const AStep: Integer);
begin
  inherited Create;
  { TCompute derives from TThread and its constructor does not start the thread;
    Start does, exactly like the TThread this replaces. }
  FreeOnTerminate := False;
  FLab := ALab;
  FStep := AStep;
  FPhase := 0;
  FSeen := 0;
  FTested := 0;
  FDone := 0;
  FError := '';
end;

procedure TSeekWorker.On_Progress(const AStage: string; ADone, ATotal: Integer);
begin
  { Called from inside the scan and certify loops. Only plain integers and a
    phase number cross to the page; nothing here touches a table the page is
    reading, because the page reads those only after Done. }
  if AStage = 'scan' then
    begin
      FPhase := 1;
      FSeen := ADone;
    end
  else if AStage = 'certify' then
    begin
      FPhase := 2;
      FTested := ADone;
      FSeen := ATotal;
    end;
end;

procedure TSeekWorker.Execute;
begin
  { TCompute's own Execute is a task pool loop; overriding it here is the same
    thing TThread's was: run this one job and finish, so WaitFor returns when
    the measurement is over. }
  try
      FLab.On_Progress := On_Progress;
      FLab.Run_All(FStep, THUMB_W, THUMB_H);
  except
      on e: Exception do
          FError := e.ClassName + ': ' + e.Message;
  end;
  FLab.On_Progress := nil;
  FPhase := 3;
  FDone := 1;
end;

{ --------------------------------------------------------------- the scene }

constructor TSeekScene.Create;
var
  M: TDemoMeta;
begin
  M.FileBase := '_903_SeekIndexLab';
  M.Title := '903  seek index lab';
  M.Subtitle := 'every seek must land on the frame it asked for';
  M.Description := 'Decode once in order to learn what every frame is, then ' +
    'seek back to each one by its own timestamp and compare.';

  inherited Create(M);
  PhaseCount := 1;

  FMediaPath := Switch_Value('--media');
  if FMediaPath = '' then
      FMediaPath := ArtifactPath('_data.mp4')
  else if ExtractFileDrive(FMediaPath) = '' then
      FMediaPath := ExeFolder + FMediaPath;
  FCertStep := StrToIntDef(Switch_Value('--step'), 1);
  if FCertStep < 1 then
      FCertStep := 1;
  FSel := Max(0, StrToIntDef(Switch_Value('--sel'), 0));
  FHelp := Switch_On('--help');
  FBusyOnly := Switch_On('--busy');
  FDirty := True;

  FPage := TMRaster.Create;
  FPage.SetSize(PAGE_W, PAGE_H, RColor(0, 0, 0));
  FPageOut := TPortRasterText.Create;
  FPageOut.SetWorkMemory(FPage);
  FPageEng := TDrawEngine.Create;
  FPageEng.ViewOptions := [];
  FPageEng.DrawInterface := FPageOut;
  FPageEng.SetSize;
  FScale := 1;
  FCellCount := 0;
end;

destructor TSeekScene.Destroy;
begin
  { A run is bounded by a few seconds (300 frames of a 640x360 clip), so the
    window can afford to wait for it. Cancelling mid stream would free a
    decoder the worker is still reading, which is the one outcome worse than a
    short wait. }
  if FWorker <> nil then
    begin
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
  FLab.Free;
  DisposeObject(FPageEng);
  DisposeObject(FPageOut);
  DisposeObject(FPage);
  inherited Destroy;
end;

procedure TSeekScene.Note(const S: string);
begin
  FNote := S;
  FNoteMs := Pb_Us_Now div 1000;
  FDirty := True;
end;

procedure TSeekScene.Count_Failures;
begin
  FFailures := 0;
  if (FLab = nil) or (FLab.Stage <> pbDone) then
      Inc(FFailures);
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
      Inc(FFailures);
  if (FLab <> nil) and (FLab.Matched <> FLab.Certified) then
      Inc(FFailures);
  if (FLab <> nil) and FLab.Thumbs_Kept and (FLab.Thumb(0) = nil) then
      Inc(FFailures);
end;

procedure TSeekScene.Start_Lab;
begin
  if FWorker <> nil then
    begin
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
  FreeAndNil(FLab);
  FLab := TPB_Lab.Create(FMediaPath);
  FBusy := True;
  FStarted := True;
  FDirty := True;
  FWorker := TSeekWorker.Create(FLab, FCertStep);
  FWorker.Start;
end;

procedure TSeekScene.Adopt_Lab;
begin
  FBusy := False;
  FSel := Clamp_I(FSel, 0, Max(0, FLab.Frame_Count - 1));
  Count_Failures;
  if FLab.Frame_Count > 0 then
      Note(Format('%d frames, %d seeks tested', [FLab.Frame_Count, FLab.Certified]))
  else if FWorker.Error_Text <> '' then
      Note('worker failed: ' + FWorker.Error_Text)
  else
      Note('nothing decoded - press O to pick a clip, F1 for the guide');
  FDirty := True;
end;

procedure TSeekScene.Run_Blocking;
var
  t0: Int64;
begin
  FreeAndNil(FLab);
  FLab := TPB_Lab.Create(FMediaPath);
  t0 := Pb_Us_Now;
  FLab.Run_All(FCertStep, THUMB_W, THUMB_H);
  FBusy := False;
  FStarted := True;
  FSel := Clamp_I(FSel, 0, Max(0, FLab.Frame_Count - 1));
  Count_Failures;
  Note(Format('%d frames, %d seeks tested in %d ms',
    [FLab.Frame_Count, FLab.Certified, (Pb_Us_Now - t0) div 1000]));
  FDirty := True;
end;

procedure TSeekScene.Tick;
var
  seen: Integer;
begin
  if FBusy and (FWorker <> nil) then
    begin
      seen := FWorker.Seen + FWorker.Tested;
      { The busy page carries two live counters; repainting the page raster is
        what shows them, and four times a second is enough for a caption that
        runs for a few seconds. }
      if seen <> FShotDone then
        begin
          FShotDone := seen;
          FDirty := True;
        end;
      if FWorker.Done <> 0 then
          Adopt_Lab;
    end;
end;

procedure TSeekScene.To_Page(const X, Y: Single; out PX, PY: Single);
begin
  if FScale <= 0 then
    begin
      PX := -1;
      PY := -1;
      Exit;
    end;
  PX := (X - FOffX) / FScale;
  PY := (Y - FOffY) / FScale;
end;

function TSeekScene.MouseDown(const X, Y: Single): Boolean;
var
  px, py, span: Single;
  i, f, n: Integer;
begin
  Result := False;
  if FBusy or (FLab = nil) or (FLab.Frame_Count <= 0) then
      Exit;
  To_Page(X, Y, px, py);

  for i := 0 to FCellCount - 1 do
    if (px >= FCell[i][0, 0]) and (px <= FCell[i][1, 0]) and
      (py >= FCell[i][0, 1]) and (py <= FCell[i][1, 1]) then
      begin
        Select_Frame(FCellKey[i]);
        Exit(True);
      end;

  if (px >= FTimeRect[0, 0]) and (px <= FTimeRect[1, 0]) and
    (py >= FTimeRect[0, 1]) and (py <= FTimeRect[1, 1]) then
    begin
      n := FLab.Frame_Count;
      if n > 0 then
        begin
          span := FTimeRect[1, 0] - FTimeRect[0, 0];
          f := Trunc((px - FTimeRect[0, 0]) / Max(1, span) * n);
          Select_Frame(Clamp_I(f, 0, n - 1));
          Result := True;
        end;
    end;
end;

function TSeekScene.MouseWheel(const ADelta: Integer): Boolean;
begin
  Result := False;
  if FBusy or (FLab = nil) or (FLab.Frame_Count <= 0) then
      Exit;
  if ADelta > 0 then
      Step_Frame(-1)
  else if ADelta < 0 then
      Step_Frame(1);
  Result := True;
end;

function TSeekScene.KeyDown(var AKey: Word): Boolean;
begin
  Result := True;
  case AKey of
    vkF1, Ord('H'):
      begin
        FHelp := not FHelp;
        FDirty := True;
      end;
    vkEscape:
      begin
        if not FHelp then
            Result := False
        else
          begin
            FHelp := False;
            FDirty := True;
          end;
      end;
    Ord('O'): Open_Clip;
    Ord('R'):
      begin
        if not FBusy then
          begin
            FSel := 0;
            Start_Lab;
            Note('rescanning ' + ExtractFileName(FMediaPath));
          end;
      end;
    Ord('S'): Save_Now;
    vkLeft:
      if not FBusy then
          Step_Frame(-1);
    vkRight:
      if not FBusy then
          Step_Frame(1);
    vkHome:
      if not FBusy then
          Select_Frame(0);
    vkEnd:
      if not FBusy and (FLab <> nil) then
          Select_Frame(FLab.Frame_Count - 1);
    Ord('N'):
      if not FBusy then
          Step_Key(1);
    Ord('P'):
      if not FBusy then
          Step_Key(-1);
  else
      Result := False;
  end;
end;

procedure TSeekScene.Select_Frame(AFrame: Integer);
begin
  if (FLab = nil) or (FLab.Frame_Count <= 0) or (FLab.Stage = pbIdle) then
      Exit;
  FSel := Clamp_I(AFrame, 0, FLab.Frame_Count - 1);
  FDirty := True;
end;

procedure TSeekScene.Step_Frame(ADelta: Integer);
begin
  Select_Frame(FSel + ADelta);
end;

procedure TSeekScene.Step_Key(ADir: Integer);
var
  i, k, best: Integer;
begin
  if FLab = nil then
      Exit;
  best := FSel;
  k := FLab.Key_Count;
  if ADir > 0 then
    begin
      for i := 0 to k - 1 do
        if FLab.Key_Frame(i) > FSel then
          begin
            best := FLab.Key_Frame(i);
            Break;
          end;
    end
  else
    begin
      for i := 0 to k - 1 do
        if FLab.Key_Frame(i) < FSel then
            best := FLab.Key_Frame(i);
    end;
  Select_Frame(best);
end;

function TSeekScene.Selected_Key_Ordinal: Integer;
var
  i, k: Integer;
begin
  Result := -1;
  if FLab = nil then
      Exit;
  k := FLab.Key_Count;
  for i := 0 to k - 1 do
    if FLab.Key_Frame(i) <= FSel then
        Result := i;
end;

procedure TSeekScene.Open_Clip;
var
  dlg: TOpenDialog;
begin
  dlg := TOpenDialog.Create(nil);
  try
      dlg.Title := 'Pick a clip to certify';
      dlg.Filter := 'Video|*.mp4;*.mov;*.m4v;*.mkv;*.avi;*.ts;*.webm|All files|*.*';
      dlg.InitialDir := ExeFolder;
      if dlg.Execute then
        begin
          FMediaPath := dlg.FileName;
          FSel := 0;
          FHelp := False;
          Start_Lab;
          Note('opening ' + ExtractFileName(FMediaPath));
        end;
  finally
      dlg.Free;
  end;
end;

procedure TSeekScene.Save_Now;
begin
  FSaveAsked := True;
  Note('wrote ' + ArtifactPath('_screen.png'));
end;

function TSeekScene.TakeSaveRequest: Boolean;
begin
  Result := FSaveAsked;
  FSaveAsked := False;
end;

procedure TSeekScene.LogUi(const AText: string);
var
  fn: string;
  sl: TStringList;
begin
  if not UiLogEnabled then
      Exit;
  fn := ArtifactPath('_ui.log');
  sl := TStringList.Create;
  try
      if FileExists(fn) then
        try
            sl.LoadFromFile(fn);
        except
            sl.Clear;
        end;
      if sl.Count > 4000 then
          sl.Clear;
      sl.Add(AText + '  |  ' + Snapshot);
      try
          sl.SaveToFile(fn);
      except
        { An unwritable log is not a reason to stop a demo. }
      end;
  finally
      sl.Free;
  end;
end;

function TSeekScene.Snapshot: string;
var
  frames, keys, stage: Integer;
begin
  { Unpacked rather than folded into the Format call: an argument list evaluates
    every branch before the call, so "IfThen(FLab = nil, 0, FLab.Frame_Count)"
    would still dereference a nil lab. }
  frames := 0;
  keys := 0;
  stage := -1;
  if FLab <> nil then
    begin
      frames := FLab.Frame_Count;
      keys := FLab.Key_Count;
      stage := Ord(FLab.Stage);
    end;
  Result := Format('busy=%d started=%d sel=%d frames=%d keys=%d stage=%d ' +
    'help=%d failures=%d scale=%.3f',
    [Ord(FBusy), Ord(FStarted), FSel, frames, keys, stage, Ord(FHelp), FFailures,
    FScale]);
end;

procedure TSeekScene.Report(const ALog: TStrings);
var
  i: Integer;
begin
  ALog.Add(Format('pb:media=%s step=%d sel=%d busy=%d',
    [ExtractFileName(FMediaPath), FCertStep, FSel, Ord(FBusy)]));
  if FLab <> nil then
    begin
      { The lab's own account first: pb:src, pb:scan, pb:seek, pb:state. The
        page adds no second opinion to those numbers. }
      for i := 0 to FLab.Log_Lines.Count - 1 do
          ALog.Add(FLab.Log_Lines[i]);
      ALog.Add(Format('pb:page frames=%d keys=%d gop=%d/%.1f/%d thumbs=%d',
        [FLab.Frame_Count, FLab.Key_Count, FLab.GOP_Min, FLab.GOP_Avg,
        FLab.GOP_Max, Ord(FLab.Thumbs_Kept)]));
      ALog.Add(Format('pb:cert certified=%d matched=%d max_delta=%d ' +
        'avg_ms=%.2f scan_ms=%d',
        [FLab.Certified, FLab.Matched, FLab.Max_Delta, FLab.Avg_Ms, FLab.Scan_Ms]));
    end;
  { Geometry, so a scripted session clicks the rectangles the page drew
    instead of rectangles derived from reading this source. }
  ALog.Add(Format('pb:rect key=%d,%d,%d,%d sel=%d,%d,%d,%d',
    [32, 136, 432, 520, 32, 532, 432, 864]));
  ALog.Add(Format('pb:rect sheet=%d,%d,%d,%d time=%.0f,%.0f,%.0f,%.0f',
    [448, 136, 1120, 556, FTimeRect[0, 0], FTimeRect[0, 1],
    FTimeRect[1, 0], FTimeRect[1, 1]]));
  ALog.Add(Format('pb:scale=%.3f off=%.1f,%.1f cells=%d',
    [FScale, FOffX, FOffY, FCellCount]));
  for i := 0 to FCellCount - 1 do
      ALog.Add(Format('pb:cell i=%d f=%d rect=%.0f,%.0f,%.0f,%.0f',
        [i, FCellKey[i], FCell[i][0, 0], FCell[i][0, 1],
        FCell[i][1, 0], FCell[i][1, 1]]));
  ALog.Add(Format('pb:failures=%d', [FFailures]));
end;

{ ------------------------------------------------------------- the raster }

procedure TSeekScene.Rebuild_Page;
begin
  FPageEng.FillBox(RectV2(0, 0, PAGE_W, PAGE_H), C(0.043, 0.051, 0.071, 1));
  Draw_Page(FPageEng);
  { Every primitive goes into the engine's command queue; nothing reaches the
    raster until Flush executes it. A picture copied out before this call is a
    black rectangle that still has the right size - the mistake the original
    made on its first build. }
  FPageEng.Flush;
  FDirty := False;
end;

procedure TSeekScene.Render(D: TDrawEngine; const Ctx: TDemoContext);
var
  W, H, dw, dh: Single;
begin
  if (not FStarted) and (not AutoMode) then
      Start_Lab;
  if AutoMode and (not FAutoRan) then
    begin
      FAutoRan := True;
      if FBusyOnly then
        begin
          { The busy page exists for a few seconds while the lab runs; --busy
            freezes it so that layout can be inspected without racing it. }
          FBusy := True;
          FDirty := True;
        end
      else
          Run_Blocking;
    end;

  if FDirty then
      Rebuild_Page;

  W := Ctx.Width;
  H := Ctx.Height;
  if (W < 8) or (H < 8) then
      Exit;
  FScale := Min(W / PAGE_W, H / PAGE_H);
  dw := PAGE_W * FScale;
  dh := PAGE_H * FScale;
  FOffX := (W - dw) / 2;
  FOffY := (H - dh) / 2;
  D.FillBox(RectV2(0, 0, W, H), C(0.012, 0.015, 0.020, 1));
  D.DrawPicture(FPage, RectV2(0, 0, PAGE_W, PAGE_H),
    RectV2(FOffX, FOffY, FOffX + dw, FOffY + dh), 1.0);
end;

{ ------------------------------------------------------------------ the page }

procedure TSeekScene.Draw_Card(D: TDrawEngine; const R: TDERect;
  const ATitle: string; AAccent: TDEColor);
begin
  D.FillBox(R, C(0.078, 0.094, 0.125, 1));
  D.FillBox(RectV2(R[0, 0], R[0, 1], R[1, 0], R[0, 1] + 3), AAccent);
  TextAt(D, R[0, 0] + 16, R[0, 1] + 12, R[1, 0] - R[0, 0] - 28, ATitle, 10,
    C(0.52, 0.60, 0.71, 1));
end;

procedure TSeekScene.Draw_Page(D: TDrawEngine);
var
  x, y: Single;
  ok: Boolean;
  chip: string;
begin
  { The faint grid the original drew across the whole page. It is what makes
    the page read as a bench rather than as a slideshow. }
  x := 0;
  while x < PAGE_W do
    begin
      D.DrawLine(Vec2(x, 0), Vec2(x, PAGE_H), C(0.062, 0.074, 0.098, 1), 1);
      x := x + 40;
    end;
  y := 0;
  while y < PAGE_H do
    begin
      D.DrawLine(Vec2(0, y), Vec2(PAGE_W, y), C(0.062, 0.074, 0.098, 1), 1);
      y := y + 40;
    end;

  TextAt(D, 32, 22, 700, 'RANDOM ACCESS  /  SEEK CERTIFICATION', 12, PB_TEAL);
  TextAt(D, 32, 40, 960, 'Seek to any frame, land on that frame', 30, PB_INK);

  ok := (FLab <> nil) and (FLab.Stage = pbDone) and (FLab.Certified > 0) and
    (FLab.Matched = FLab.Certified);
  if ok then
      TextAt(D, PAGE_W - 560, 52, 528, 'EVERY SEEK LANDED ON ITS FRAME', 13, PB_GREEN)
  else if FLab <> nil then
    begin
      chip := Format('%d MISMATCH', [FLab.Certified - FLab.Matched]);
      TextAt(D, PAGE_W - 560, 52, 528, chip, 13, PB_RED);
    end;

  if (FNote <> '') and ((Pb_Us_Now div 1000) - FNoteMs < 6000) then
      TextAt(D, 32, 92, PAGE_W - 64, FNote, 12, PB_TEAL)
  else if FLab <> nil then
      TextAt(D, 32, 92, PAGE_W - 64, FLab.Source_Line, 12, PB_FAINT)
  else
      TextAt(D, 32, 92, PAGE_W - 64, 'no clip yet: ' + ExtractFileName(FMediaPath),
        12, PB_FAINT);
  D.DrawLine(Vec2(32, 120), Vec2(PAGE_W - 32, 120), C(0.14, 0.18, 0.24, 1), 1);

  Draw_Index_Card(D, RectV2(32, 136, 432, 520));
  Draw_Selected_Card(D, RectV2(32, 532, 432, 864));
  Draw_Sheet_Card(D, RectV2(448, 136, 1120, 556));
  Draw_Timeline_Card(D, RectV2(448, 568, 1120, 700));
  Draw_Log_Card(D, RectV2(448, 712, 1120, 864));
  Draw_Cert_Card(D, RectV2(1136, 136, 1568, 556));
  Draw_Gop_Card(D, RectV2(1136, 568, 1568, 864));
  Draw_Footer(D);
  if FBusy then
      Draw_Busy(D)
  else if (FLab = nil) or (FLab.Frame_Count <= 0) then
      Draw_Empty(D);
  if FHelp then
      Draw_Help(D);
end;

procedure TSeekScene.Draw_Footer(D: TDrawEngine);
begin
  D.FillBox(RectV2(32, 868, PAGE_W - 32, PAGE_H - 6), C(0.062, 0.074, 0.098, 1));
  TextAt(D, 44, 872, PAGE_W - 88,
    'CLICK a tile or the timeline to pick a frame     ' +
    '|     LEFT / RIGHT or the WHEEL  step one frame     ' +
    '|     N / P  next / previous keyframe     ' +
    '|     HOME / END     |     O  open a clip     R  rescan     S  save     ' +
    '|     F1  what is all this', 11, C(0.62, 0.70, 0.81, 1));
end;

procedure TSeekScene.Draw_Busy(D: TDrawEngine);
var
  R: TDERect;
  line: string;
  frac: Single;
begin
  R := RectV2(368, 340, 1232, 560);
  D.FillBox(R, C(0.070, 0.085, 0.113, 1));
  D.DrawBox(R, PB_AMBER, 2);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 26, 800, 'READING THE CLIP', 24, PB_AMBER);
  TextAt(D, R[0, 0] + 30, R[0, 1] + 70, 800, ExtractFileName(FMediaPath), 12,
    C(0.62, 0.70, 0.81, 1));
  TextAt(D, R[0, 0] + 30, R[0, 1] + 108, 800,
    'decoding once in order to learn what every frame really is,', 12, PB_INK);
  TextAt(D, R[0, 0] + 30, R[0, 1] + 128, 800,
    'then seeking back to each one and comparing.', 12, PB_INK);

  { The original could only say "about eight seconds"; a background job can say
    which pass it is in and how far it has come. }
  if FWorker <> nil then
    begin
      if FWorker.Phase = 1 then
        begin
          line := Format('pass 1 of 2  -  scanning, %d frames decoded', [FWorker.Seen]);
          frac := 0;
        end
      else if FWorker.Phase = 2 then
        begin
          line := Format('pass 2 of 2  -  certifying, %d of %d seeks tested',
            [FWorker.Tested, FWorker.Seen]);
          if FWorker.Seen > 0 then
              frac := FWorker.Tested / FWorker.Seen
          else
              frac := 0;
        end
      else
        begin
          line := 'finishing';
          frac := 1;
        end;
    end
  else
    begin
      line := 'starting';
      frac := 0;
    end;
  TextAt(D, R[0, 0] + 30, R[0, 1] + 166, 800, line, 11, C(0.38, 0.45, 0.55, 1));
  D.FillBox(RectV2(R[0, 0] + 30, R[0, 1] + 186, R[1, 0] - 30, R[0, 1] + 192),
    C(0.14, 0.17, 0.21, 1));
  if frac > 0 then
      D.FillBox(RectV2(R[0, 0] + 30, R[0, 1] + 186,
        R[0, 0] + 30 + (R[1, 0] - R[0, 0] - 60) * Min(1.0, frac), R[0, 1] + 192),
        PB_GREEN);

  TextAt(D, R[0, 0] + 30, R[1, 1] - 34, 800, 'F1  the guide, while you wait',
    12, PB_TEAL);
end;

procedure TSeekScene.Draw_Empty(D: TDrawEngine);
var
  R: TDERect;
  head, why: string;
begin
  R := RectV2(368, 286, 1232, 646);
  D.FillBox(R, C(0.070, 0.085, 0.113, 1));
  D.DrawBox(R, PB_AMBER, 2);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 26, 800, 'NO CLIP LOADED', 26, PB_AMBER);
  TextAt(D, R[0, 0] + 30, R[0, 1] + 74, 800,
    'The window is up and every panel is live - there is simply nothing to certify yet.',
    12, PB_INK);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 112, 800, 'LOOKED FOR', 9, PB_FAINT);
  TextAt(D, R[0, 0] + 30, R[0, 1] + 128, 800, FMediaPath, 12,
    C(0.62, 0.70, 0.81, 1));

  if FileExists(FMediaPath) then
    begin
      head := 'the file is there but nothing decoded';
      why := 'look at the decoder line this page prints above the panels';
    end
  else
    begin
      head := 'that file is not there';
      why := 'copy <exe>_data.mp4 beside the exe, or pass --media=<name>';
    end;
  TextAt(D, R[0, 0] + 30, R[0, 1] + 158, 800, head, 11, PB_FAINT);
  TextAt(D, R[0, 0] + 30, R[0, 1] + 178, 800, why, 11, PB_FAINT);

  D.DrawLine(Vec2(R[0, 0] + 30, R[0, 1] + 216),
    Vec2(R[1, 0] - 30, R[0, 1] + 216), C(0.16, 0.20, 0.27, 1), 1);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 232, 30, '1', 18, PB_TEAL);
  TextAt(D, R[0, 0] + 62, R[0, 1] + 232, 760, 'press O and pick a video', 15, PB_INK);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 268, 30, '2', 18, PB_TEAL);
  TextAt(D, R[0, 0] + 62, R[0, 1] + 268, 760,
    'or drop <exe>_data.mp4 beside the executable and press R', 15, PB_INK);

  TextAt(D, R[0, 0] + 30, R[0, 1] + 304, 30, '3', 18, PB_TEAL);
  TextAt(D, R[0, 0] + 62, R[0, 1] + 304, 760,
    'or write the page unattended: <exe> --ui-shot', 15, PB_INK);

  TextAt(D, R[0, 0] + 30, R[1, 1] - 34, 800,
    'F1  the full guide, including what every number here means', 12, PB_TEAL);
end;

procedure TSeekScene.Draw_Index_Card(D: TDrawEngine; const R: TDERect);
var
  i, k, n, y, gop, sel_key, key: Integer;
  rec: TPB_Frame_Rec;
begin
  Draw_Card(D, R, 'KEYFRAME INDEX', PB_AMBER);
  TextAt(D, R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - R[0, 0] - 28,
    'the frames a seek can land on', 9, PB_FAINT);
  if FLab = nil then
      Exit;

  k := FLab.Key_Count;
  { Twelve rows of 24 px fit between the sub-line and the footer; a thirteenth
    would be drawn over the frame count, which is exactly what the original's
    first layout did. }
  n := Min(k, 12);
  sel_key := Selected_Key_Ordinal;
  for i := 0 to n - 1 do
    begin
      key := FLab.Key_Frame(i);
      rec := FLab.Frame_Rec(key);
      y := Trunc(R[0, 1]) + 50 + i * 24;
      if i = sel_key then
          D.FillBox(RectV2(R[0, 0] + 8, y - 2, R[1, 0] - 8, y + 21),
            C(0.13, 0.17, 0.23, 1));

      TextAt(D, R[0, 0] + 18, y, 24, Format('%.2d', [i + 1]), 10, PB_FAINT);
      TextAt(D, R[0, 0] + 48, y - 1, 100, FormatFloat('0.000', rec.Time) + ' s',
        12, PB_INK);
      TextAt(D, R[0, 0] + 160, y - 1, 88, Format('f %d', [key]), 12, PB_DIM);

      if i + 1 < k then
          gop := FLab.Key_Frame(i + 1) - key
      else
          gop := FLab.Frame_Count - key;
      TextAt(D, R[0, 0] + 262, y - 1, 50, Format('+%d', [gop]), 12, PB_FAINT);
      TextAt(D, R[0, 0] + 330, y - 1, 60, 'I', 12, PB_AMBER);
    end;
  if k > n then
      TextAt(D, R[0, 0] + 16, R[1, 1] - 40, R[1, 0] - R[0, 0] - 28,
        Format('+ %d more', [k - n]), 10, PB_TEAL)
  else if k = 0 then
      TextAt(D, R[0, 0] + 16, R[1, 1] - 40, R[1, 0] - R[0, 0] - 28,
        'no keyframe flagged by the decoder', 11, PB_FAINT);

  TextAt(D, R[0, 0] + 16, R[1, 1] - 22, R[1, 0] - R[0, 0] - 28,
    Format('%d keyframes in %d frames', [k, FLab.Frame_Count]), 10, PB_FAINT);
end;

procedure TSeekScene.Draw_Selected_Card(D: TDrawEngine; const R: TDERect);
var
  rec: TPB_Frame_Rec;
  si: Integer;
  srec: TPB_Seek_Rec;
  th: TMRaster;
  pw, ph, dx, dy, dw, dh, x0, y0, py: Single;
  verdict: string;
  vc: TDEColor;
begin
  Draw_Card(D, R, 'SELECTED FRAME', PB_TEAL);
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
    begin
      TextAt(D, R[0, 0] + 16, R[0, 1] + 48, R[1, 0] - R[0, 0] - 32,
        'reading the clip...', 12, PB_FAINT);
      Exit;
    end;

  rec := FLab.Frame_Rec(FSel);
  x0 := R[0, 0] + 16;
  y0 := R[0, 1] + 40;
  pw := R[1, 0] - R[0, 0] - 32;
  ph := pw * 9 / 16;

  th := FLab.Thumb(FSel);
  if th <> nil then
    begin
      if th.Width / Max(1, th.Height) > pw / ph then
        begin
          dw := pw;
          dh := pw * th.Height / Max(1, th.Width);
        end
      else
        begin
          dh := ph;
          dw := ph * th.Width / Max(1, th.Height);
        end;
      dx := x0 + (pw - dw) / 2;
      dy := y0 + (ph - dh) / 2;
      D.DrawPicture(th, RectV2(0, 0, th.Width, th.Height),
        RectV2(dx, dy, dx + dw, dy + dh), 1.0);
    end;
  D.DrawBox(RectV2(x0, y0, x0 + pw, y0 + ph), C(0.24, 0.30, 0.40, 1), 1);

  { Three compact lines instead of six stacked label/value pairs: the picture
    takes 207 of the 332 px inside this card. }
  py := y0 + ph + 8;
  TextAt(D, x0, py, R[1, 0] - R[0, 0] - 32,
    Format('FRAME %d     T %s s     TYPE %s     KEY %s',
    [FSel, FormatFloat('0.000', rec.Time),
    Copy('IXPB?', Clamp_I(rec.Pic, 0, 4) + 1, 1), If_S(rec.Key, 'yes', 'no')]),
    12, PB_INK);

  if rec.Key then
      vc := PB_AMBER
  else
      vc := PB_DIM;
  TextAt(D, x0, py + 24, R[1, 0] - R[0, 0] - 32, 'LUMA SUM  ' + PB_K(rec.Luma),
    12, vc);

  si := FLab.Seek_Index_Of(FSel);
  if si >= 0 then
    begin
      srec := FLab.Seek_Rec(si);
      if srec.Match then
        begin
          verdict := Format('SEEK TEST  match  %.1f ms', [srec.Ms]);
          vc := PB_GREEN;
        end
      else
        begin
          verdict := 'SEEK TEST  MISMATCH  delta ' + PB_K(srec.Got - srec.Want);
          vc := PB_RED;
        end;
    end
  else
    begin
      verdict := 'SEEK TEST  not certified at this step';
      vc := PB_FAINT;
    end;
  TextAt(D, x0, py + 48, R[1, 0] - R[0, 0] - 32, verdict, 12, vc);
end;

procedure TSeekScene.Draw_Sheet_Card(D: TDrawEngine; const R: TDERect);
var
  i, k, key, row, col: Integer;
  cw, chh, gx, gy, x0, y0: Single;
  cell: TDERect;
  th: TMRaster;
  rec: TPB_Frame_Rec;
  sel_key: Integer;
begin
  Draw_Card(D, R, 'CONTACT SHEET', PB_TEAL);
  { Cleared here, not in the click handler: what a click may hit is exactly what
    this pass drew. }
  FCellCount := 0;
  for i := 0 to SHEET_CELLS - 1 do
      FCellKey[i] := -1;
  if FLab = nil then
      Exit;

  TextAt(D, R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - R[0, 0] - 28,
    'one tile per keyframe, drawn from the scan pass - no second decode', 9, PB_FAINT);

  cw := 148;
  chh := 83;
  gx := 14;
  gy := 24;
  x0 := R[0, 0] + 18;
  y0 := R[0, 1] + 52;
  k := FLab.Key_Count;
  sel_key := Selected_Key_Ordinal;

  for i := 0 to SHEET_CELLS - 1 do
    begin
      row := i div 4;
      col := i mod 4;
      cell := RectV2(x0 + col * (cw + gx), y0 + row * (chh + gy),
        x0 + col * (cw + gx) + cw, y0 + row * (chh + gy) + chh);
      FCell[i] := cell;
      D.FillBox(cell, C(0.055, 0.066, 0.088, 1));

      if i < k then
        begin
          key := FLab.Key_Frame(i);
          FCellKey[i] := key;
          Inc(FCellCount);
          th := FLab.Thumb(key);
          if th <> nil then
              D.DrawPicture(th, RectV2(0, 0, th.Width, th.Height), cell, 1.0);
          if i = sel_key then
              D.DrawBox(cell, PB_AMBER, 2)
          else
              D.DrawBox(cell, C(0.20, 0.25, 0.33, 1), 1);
          rec := FLab.Frame_Rec(key);
          TextAt(D, cell[0, 0], cell[1, 1] + 3, cell[1, 0] - cell[0, 0],
            Format('%.2d   f %d   %s s', [i + 1, key,
            FormatFloat('0.000', rec.Time)]), 9, PB_DIM);
        end
      else
          Dot_Box(D, cell, C(0.16, 0.20, 0.27, 1));
    end;

  TextAt(D, R[0, 0] + 18, R[1, 1] - 24, 620,
    Format('%d keyframes  /  selected f %d  /  %s thumbnails at %dx%d',
    [k, FSel, If_S(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count), 'no'),
    THUMB_W, THUMB_H]), 10, PB_FAINT);
  TextAt(D, R[1, 0] - 200, R[1, 1] - 24, 184, 'click a tile to select', 9, PB_INK);
end;

procedure TSeekScene.Draw_Timeline_Card(D: TDrawEngine; const R: TDERect);
var
  i, n: Integer;
  rec: TPB_Frame_Rec;
  bx0, bw, px, x, base, hgt: Single;
begin
  Draw_Card(D, R, 'TIMELINE', PB_TEAL);
  TextAt(D, R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - R[0, 0] - 276,
    'bar height is picture type; amber is a keyframe', 9, PB_FAINT);
  TextAt(D, R[1, 0] - 120, R[0, 1] + 30, 14, 'I', 10, PB_AMBER);
  TextAt(D, R[1, 0] - 92, R[0, 1] + 30, 14, 'P', 10, PB_DIM);
  TextAt(D, R[1, 0] - 64, R[0, 1] + 30, 14, 'B', 10, PB_FAINT);
  if FLab = nil then
      Exit;

  n := FLab.Frame_Count;
  bx0 := R[0, 0] + 18;
  bw := R[1, 0] - R[0, 0] - 36;
  { 108 keeps the axis labels inside the card: at 116 the last text row landed
    four pixels below the card's bottom edge. }
  base := R[0, 1] + 108;
  FTimeRect := RectV2(bx0, base - 52, bx0 + bw, base + 6);

  D.FillBox(RectV2(bx0, base - 52, bx0 + bw, base), C(0.055, 0.066, 0.088, 1));
  if n > 0 then
    begin
      px := bw / n;
      for i := 0 to n - 1 do
        begin
          rec := FLab.Frame_Rec(i);
          if rec.Key then
            begin
              hgt := 42;
              D.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4,
                base), PB_AMBER);
            end
          else if rec.Pic = 3 then
            begin
              hgt := 12;
              D.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4,
                base), C(0.26, 0.32, 0.42, 1));
            end
          else
            begin
              hgt := 22;
              D.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4,
                base), C(0.42, 0.62, 0.62, 1));
            end;
        end;
      { The selection is a column, not a tick, so it stays visible on top of a
        keyframe bar it happens to sit on. }
      x := bx0 + (FSel + 0.5) * px;
      D.DrawLine(Vec2(x, base - 50), Vec2(x, base + 2), PB_INK, 2);
      D.FillBox(RectV2(x - 3, base - 53, x + 3, base - 47), PB_INK);
    end;
  D.DrawLine(Vec2(bx0, base), Vec2(bx0 + bw, base), C(0.24, 0.30, 0.40, 1), 1);

  TextAt(D, bx0, base + 4, 120, '0.000 s', 9, PB_FAINT);
  TextAt(D, bx0 + bw - 120, base + 4, 120, FormatFloat('0.000', FLab.Duration) + ' s',
    9, PB_FAINT);
  TextAt(D, bx0 + 140, base + 4, bw - 280,
    Format('selected f %d at %s s', [FSel,
    FormatFloat('0.000', FLab.Frame_Rec(FSel).Time)]), 10, PB_INK);
end;

procedure TSeekScene.Draw_Log_Card(D: TDrawEngine; const R: TDERect);
var
  i, n0, j: Integer;
  s: string;
  sl: TStringList;
begin
  Draw_Card(D, R, 'RUN LOG', C(0.40, 0.55, 0.75, 1));
  TextAt(D, R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - R[0, 0] - 28,
    'the same lines <exe>_run.log carries', 9, PB_FAINT);
  if FLab = nil then
      Exit;

  sl := FLab.Log_Lines;
  if sl = nil then
      Exit;
  n0 := Max(0, sl.Count - PB_LOG_SHOWN);
  j := 0;
  for i := n0 to sl.Count - 1 do
    begin
      s := sl[i];
      if Length(s) > 118 then
          s := Copy(s, 1, 118);
      TextAt(D, R[0, 0] + 16, R[0, 1] + 48 + j * 14, R[1, 0] - R[0, 0] - 28,
        s, 10, C(0.60, 0.68, 0.78, 1));
      Inc(j);
    end;
end;

procedure TSeekScene.Draw_Cert_Card(D: TDrawEngine; const R: TDERect);
var
  i, si, n: Integer;
  srec: TPB_Seek_Rec;
  y: Single;
  ok: Boolean;
  row_c, verdict_c: TDEColor;
  line: string;
begin
  Draw_Card(D, R, 'CERTIFICATION', PB_GREEN);
  if FLab = nil then
      Exit;

  ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
  if ok then
      verdict_c := PB_GREEN
  else
      verdict_c := PB_RED;
  { The numeral is the card's headline, so it gets its own band and the caption
    gets one of its own: in the port the raster font's ink is taller than the
    size suggests (46 draws ink about 37 px high starting 19 px below the box
    top), and a caption placed at the numeral's old baseline was touched by it. }
  TextAt(D, R[0, 0] + 16, R[0, 1] + 32, R[1, 0] - R[0, 0] - 32,
    Format('%d / %d', [FLab.Matched, FLab.Certified]), 46, verdict_c);
  TextAt(D, R[0, 0] + 16, R[0, 1] + 100, R[1, 0] - R[0, 0] - 32,
    'seek requests that returned their own frame', 9, PB_FAINT);

  y := R[0, 1] + 126;
  TextAt(D, R[0, 0] + 16, y, 174, 'MISMATCH', 9, PB_FAINT);
  TextAt(D, R[0, 0] + 16, y + 11, 174, Format('%d', [FLab.Certified - FLab.Matched]),
    15, verdict_c);
  TextAt(D, R[0, 0] + 200, y, R[1, 0] - R[0, 0] - 216, 'MAX LUMA DELTA', 9, PB_FAINT);
  TextAt(D, R[0, 0] + 200, y + 11, R[1, 0] - R[0, 0] - 216, PB_K(FLab.Max_Delta),
    15, PB_INK);

  y := y + 40;
  TextAt(D, R[0, 0] + 16, y, 174, 'AVG SEEK', 9, PB_FAINT);
  TextAt(D, R[0, 0] + 16, y + 11, 174, FormatFloat('0.0', FLab.Avg_Ms) + ' ms',
    15, PB_TEAL);
  TextAt(D, R[0, 0] + 200, y, R[1, 0] - R[0, 0] - 216, 'MIN / MAX', 9, PB_FAINT);
  TextAt(D, R[0, 0] + 200, y + 11, R[1, 0] - R[0, 0] - 216,
    FormatFloat('0.0', FLab.Min_Ms) + ' / ' + FormatFloat('0.0', FLab.Max_Ms) + ' ms',
    13, PB_DIM);

  y := y + 46;
  D.DrawLine(Vec2(R[0, 0] + 16, y), Vec2(R[1, 0] - 16, y), C(0.16, 0.20, 0.27, 1), 1);
  y := y + 8;
  TextAt(D, R[0, 0] + 16, y, R[1, 0] - R[0, 0] - 32,
    'FRAME    WANT            GOT             MS     RESULT', 9, PB_FAINT);

  si := FLab.Seek_Index_Of(FSel);
  if si < 0 then
      si := 0;
  n := Min(8, FLab.Certified);
  for i := 0 to n - 1 do
    begin
      if si + i >= FLab.Certified then
          Break;
      srec := FLab.Seek_Rec(si + i);
      if srec.Match then
          row_c := PB_DIM
      else
          row_c := PB_RED;
      y := y + 18;
      line := Format('f %-5d %-15s %-15s %5.1f  %s',
        [srec.Target, PB_K(srec.Want), PB_K(srec.Got), srec.Ms,
        If_S(srec.Match, 'landed', 'OFF')]);
      TextAt(D, R[0, 0] + 16, y, R[1, 0] - R[0, 0] - 32, line, 10, row_c);
    end;
  if FLab.Certified > si + n then
      TextAt(D, R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - R[0, 0] - 32,
        Format('+ %d more tested', [FLab.Certified - si - n]), 9, PB_FAINT)
  else if FLab.Certified = 0 then
      TextAt(D, R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - R[0, 0] - 32,
        'the certifying pass did not run', 10, PB_RED);
end;

procedure TSeekScene.Draw_Gop_Card(D: TDrawEngine; const R: TDERect);
var
  y: Single;

  procedure Row(const ALabel, AValue: string; AC: TDEColor);
  begin
    TextAt(D, R[0, 0] + 16, y, 184, ALabel, 9, PB_FAINT);
    TextAt(D, R[0, 0] + 16, y + 10, R[1, 0] - R[0, 0] - 32, AValue, 13, AC);
    y := y + 38;
  end;

begin
  Draw_Card(D, R, 'GOP SHAPE', PB_AMBER);
  if FLab = nil then
      Exit;
  y := R[0, 1] + 42;

  Row('KEYFRAMES', Format('%d of %d frames', [FLab.Key_Count, FLab.Frame_Count]),
    PB_AMBER);
  Row('GOP  MIN / AVG / MAX', Format('%d  /  %.1f  /  %d',
    [FLab.GOP_Min, FLab.GOP_Avg, FLab.GOP_Max]), PB_INK);
  Row('DECLARED / SCANNED', Format('%d  /  %d',
    [FLab.Declared_Frames, FLab.Frame_Count]), PB_DIM);
  Row('DURATION  /  FPS', Format('%s s  /  %.2f',
    [FormatFloat('0.000', FLab.Duration), FLab.FPS]), PB_DIM);
  Row('CODEC  /  FRAME SIZE', Format('%s  /  %dx%d',
    [FLab.Codec_Name, FLab.Frame_W, FLab.Frame_H]), PB_DIM);
  Row('THUMBNAILS', Format('%s at %dx%d',
    [If_S(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count) + ' kept', 'not kept'),
    THUMB_W, THUMB_H]), PB_TEAL);
  TextAt(D, R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - R[0, 0] - 32,
    'arrows / wheel step one frame, N and P step one keyframe', 9, PB_FAINT);
end;

procedure TSeekScene.Draw_Help(D: TDrawEngine);
var
  yL, yR, xL, xR, wL, wR: Single;
  R: TDERect;

  procedure Ln(const S: string; ASize: Integer; AC: TDEColor; AGap: Single);
  begin
    TextAt(D, xL, yL, wL, S, ASize, AC);
    yL := yL + AGap;
  end;

  procedure LnR(const S: string; ASize: Integer; AC: TDEColor; AGap: Single);
  begin
    TextAt(D, xR, yR, wR, S, ASize, AC);
    yR := yR + AGap;
  end;

begin
  D.FillBox(RectV2(0, 0, PAGE_W, PAGE_H), C(0.020, 0.026, 0.038, 1));
  { Ends where the prose ends: the two columns close at y 633, and a panel
    running to 860 left 220 px of nothing under them. }
  R := RectV2(60, 44, PAGE_W - 60, 700);
  D.FillBox(R, C(0.062, 0.076, 0.102, 1));
  D.DrawBox(R, PB_TEAL, 2);

  TextAt(D, R[0, 0] + 38, R[0, 1] + 26, 900, 'HOW TO READ THIS PAGE', 22, PB_INK);
  TextAt(D, R[1, 0] - 300, R[0, 1] + 32, 262, 'F1 or ESC closes this', 12, PB_TEAL);
  D.DrawLine(Vec2(R[0, 0] + 38, R[0, 1] + 76), Vec2(R[1, 0] - 38, R[0, 1] + 76),
    C(0.16, 0.20, 0.27, 1), 1);

  xL := R[0, 0] + 38;
  wL := 660;
  xR := R[0, 0] + 760;
  wR := 660;
  yL := R[0, 1] + 92;
  yR := yL;

  Ln('WHAT THIS IS', 13, PB_TEAL, 26);
  Ln('Every seek on this page is one question: when the player is asked', 11, PB_INK, 17);
  Ln('for frame 47, does it hand back frame 47 - or does it hand back', 11, PB_INK, 17);
  Ln('frame 30, the last keyframe, and hope nobody looks?', 11, PB_INK, 17);
  yL := yL + 6;
  Ln('A seek that returns the wrong picture does not look broken. It shows', 11, PB_DIM, 17);
  Ln('up months later, as a one frame flash in a render or a wrong frame', 11, PB_DIM, 17);
  Ln('in a subtitle pass. So the clip is decoded once, in order, and the', 11, PB_DIM, 17);
  Ln('luma sum of every frame is kept as truth. Then every frame is asked', 11, PB_DIM, 17);
  Ln('for by its own timestamp and compared with that truth.', 11, PB_DIM, 17);
  yL := yL + 12;

  Ln('HOW TO DRIVE IT', 13, PB_TEAL, 26);
  Ln('click a tile, or the timeline          select that frame', 11, PB_INK, 18);
  Ln('LEFT / RIGHT, or the wheel             one frame', 11, PB_INK, 18);
  Ln('N / P                                  one keyframe', 11, PB_INK, 18);
  Ln('HOME / END                             first / last frame', 11, PB_INK, 18);
  Ln('O                                      open another clip', 11, PB_INK, 18);
  Ln('R                                      rescan this clip', 11, PB_INK, 18);
  Ln('S                       write <exe>_screen.png beside the log', 11, PB_INK, 18);
  Ln('F1 / H / ESC                           this panel', 11, PB_INK, 18);
  yL := yL + 12;

  Ln('READING THE VERDICT', 13, PB_TEAL, 26);
  Ln('"300 / 300" with MAX LUMA DELTA 0 means every seek came back with', 11, PB_DIM, 17);
  Ln('the frame it asked for. A non zero delta means a wrong picture even', 11, PB_DIM, 17);
  Ln('when the count looks green: the delta is summed over the luma plane,', 11, PB_DIM, 17);
  Ln('so one frame of slip moves it by tens of thousands.', 11, PB_DIM, 17);

  LnR('THE SEVEN PANELS', 13, PB_TEAL, 26);
  LnR('KEYFRAME INDEX   the frames a seek may land on, and the distance', 10, PB_DIM, 16);
  LnR('                 to the next one', 10, PB_DIM, 16);
  LnR('SELECTED FRAME   the frame you picked: its type, its luma, and its', 10, PB_DIM, 16);
  LnR('                 own seek verdict', 10, PB_DIM, 16);
  LnR('CONTACT SHEET    the keyframes as pictures - click one', 10, PB_DIM, 16);
  LnR('TIMELINE         one bar per frame: amber keyframe, tall P, short B;', 10, PB_DIM, 16);
  LnR('                 the white column is the selection', 10, PB_DIM, 16);
  LnR('RUN LOG          the lines <exe>_run.log carries', 10, PB_DIM, 16);
  LnR('CERTIFICATION    how many seeks landed, and the last eight in a table', 10, PB_DIM, 16);
  LnR('GOP SHAPE        keyframe spacing, declared vs scanned frames, codec', 10, PB_DIM, 16);
  yR := yR + 12;

  LnR('WHY THIS IS THE HARD PART', 13, PB_TEAL, 26);
  LnR('Only the first frame of a GOP is stored whole; every frame after it', 11, PB_DIM, 17);
  LnR('is a difference. Ask for one of those and the reader must go back to', 11, PB_DIM, 17);
  LnR('the keyframe and decode forward, dropping the frames in between. Drop', 11, PB_DIM, 17);
  LnR('one too many or one too few and the picture is merely plausible - so', 11, PB_DIM, 17);
  LnR('this had to be measured, not eyeballed.', 11, PB_DIM, 17);
  yR := yR + 12;

  LnR('THE CLIP THIS SHIPS WITH', 13, PB_TEAL, 26);
  LnR('<exe>_data.mp4   300 frames, 10 keyframes, 320x240 @ 30 fps', 10, PB_DIM, 16);
  LnR('GOP 30, keyint_min 30, scene cut off, crf 20, decoded here as', 10, PB_DIM, 16);
  LnR('I P P P ... - one keyframe every thirty frames.', 10, PB_FAINT, 16);
  yR := yR + 12;

  LnR('COMMAND LINE', 13, PB_TEAL, 26);
  LnR('<exe> --media=<clip> --step=N --sel=N --help --ui-shot', 10, PB_DIM, 16);
  LnR('no switches   ->  this window', 10, PB_DIM, 16);
  LnR('--ui-shot     ->  unattended: <exe>_screen.png and <exe>_run.log', 10, PB_DIM, 16);
end;

end.
