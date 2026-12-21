unit _904_SeekIndexFMX.Frm;

{
  THE WINDOW  (FMX, direct)
  ========================

  One paint box, one draw engine bound to its canvas, one timer. There is no
  page bitmap and no second blit: the paint handler lays the page out from the
  control size and draws it, and a mouse position is hit tested in the same
  coordinates, so a click cannot land a frame late.

  THE CLOCK
  ---------
  The scan and the certification are advanced in slices from the timer: ten
  frames of scan, or one seek, per tick. Seven seconds of measurement then costs
  the interface nothing visible — the progress bar really moves, the tiles fill
  in as they are decoded, and the window keeps resizing and repainting while it
  works. A worker thread would have needed a lock around every table; slicing
  needs none and cannot deadlock with the paint that is reading the same tables.

  UNATTENDED
  ----------
  Any argument other than --ui runs the same lab to completion and renders the
  same page into a 1600 x 900 PNG through the same scene code, then writes
  status.log and exits with the number of failed checks.
}

interface

uses
  System.SysUtils, System.Classes, System.Math, System.Types, System.UITypes,
  System.StrUtils, System.Diagnostics,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects, FMX.Graphics, FMX.Dialogs,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine, Z.DrawEngine.FMX,
  _904_SeekIndexFMX.Engine, _904_SeekIndexFMX.Scene;

const
  PAGE_W = 1600;
  PAGE_H = 900;
  THUMB_W = 192;
  THUMB_H = 108;
  { Frames per tick for the scan. Above ~16 the interface starts to stutter,
    below ~6 the bar crawls; 10 keeps a 300 frame scan under two seconds in
    slices while each tick stays around 15 ms of work. }
  SCAN_SLICE = 10;
  { One seek costs ~25 ms, which is already most of a 30 ms tick. }
  CERT_SLICE = 1;
  { Wall clock a single clock tick may spend on measurement before it has to let
    the interface paint again. }
  TICK_BUDGET_MS = 30;

type
  TSeekFMXForm = class(TForm)
    Surface: TPaintBox;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char;
      Shift: TShiftState);
    procedure SurfacePaint(Sender: TObject; Canvas: TCanvas);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Single);
    procedure SurfaceMouseLeave(Sender: TObject);
    procedure SurfaceMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; var Handled: Boolean);
    procedure Tick(Sender: TObject);
  private
    FScene: TSeekScene;
    FIntf: TDrawEngineInterface_FMX;
    FEng: TDrawEngine;
    FClock: TTimer;
    FLab: TPB_Lab;
    FWorkDir: string;
    FMedia: string;
    FStep: Integer;
    FHelp: Boolean;
    FFailures: Integer;
    FTick_Count: Integer;
    FLast_Ch: Char;
    FLast_Ch_Ms: Cardinal;
    FPending: Boolean;
    FDone: Boolean;
    FNote: string;
    FLastPaint_Ms: Double;
    FPaint_Count: Integer;

    procedure Bind_Engine;
    procedure Note(const S: string);
    procedure Log_Paint(const ATag: string);
    procedure Report(const AWhere, AMsg: string);
    procedure Advance;
    procedure Seal_Run;
    procedure Open_Media(const APath: string);
    procedure Select_Frame(AFrame: Integer);
    procedure Step_Frame(ADelta: Integer);
    procedure Step_Key(ADir: Integer);
    procedure Open_Clip;
    procedure Rescan;
    procedure Save_Page_File;
    function Selected_Key_Ordinal: Integer;
    procedure Count_Failures;
    procedure Write_Status(const APath: string);
    function Render_Still(const APath: string; const AW, AH: Integer): Boolean;
    function Resolve_Work_Dir: string;
    function Resolve_Media(const AWorkDir: string): string;
  public
    function Has_Args: Boolean;
    function Wants_Ui: Boolean;
    procedure Begin_Live;
    function Run_Capture: Boolean;
    property Failures: Integer read FFailures;
  end;

var
  SeekFMXForm: TSeekFMXForm;

implementation

{$R *.fmx}

const
  { The optional config beside the exe.  It is not required any more: the
    defaults are the executable's own folder and <exe>_data.mp4, so a bare copy
    of the binary folder runs as it is. }
  INI_NAME = '_904_SeekIndexFMX_config.ini';

function Clamp_I(const V, Lo, Hi: Integer): Integer;
begin
  if V < Lo then
      Result := Lo
  else if V > Hi then
      Result := Hi
  else
      Result := V;
end;

function Ini_Path: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + INI_NAME;
end;

{ A value in the ini may be absolute or relative. A relative one is taken from the
  exe folder, which is what lets an exe, its ini and a data folder be copied
  together and still find each other. }
function Resolve_Path(const S: string): string;
begin
  Result := S;
  if S = '' then
      exit;
  if (Length(S) >= 2) and (S[2] = ':') then
      exit;                                   { <drive>:\... }
  if (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\') then
      exit;                                   { \\server\share }
  if S[1] = '\' then
      exit;                                   { \folder on the current drive }
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + S;
end;

function Ini_Value(const AKey: string): string;
var
  SL: TStringList;
  I, P: Integer;
  S: string;
begin
  Result := '';
  if not FileExists(Ini_Path) then
      exit;  SL := TStringList.Create;
  try
      SL.LoadFromFile(Ini_Path);
      for I := 0 to SL.Count - 1 do
        begin
          S := Trim(SL[I]);
          if (S = '') or (S[1] = ';') or (S[1] = '#') then
              Continue;
          P := Pos('=', S);
          if (P > 0) and (LowerCase(Trim(Copy(S, 1, P - 1))) = LowerCase(AKey)) then
              exit(Trim(Copy(S, P + 1, MaxInt)));
        end;
  finally
      SL.Free;
  end;
end;

function Switch_On(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), AName) then
        exit(True);
end;

function Switch_Value(const AName: string): string;
var
  I, P: Integer;
  S: string;
begin
  Result := '';
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      P := Pos('=', S);
      if (P > 0) and (LowerCase(Copy(S, 1, P - 1)) = LowerCase(AName)) then
          exit(Copy(S, P + 1, MaxInt));
    end;
end;

function First_Media_In(const ADir: string): string;
var
  SR: TSearchRec;
begin
  Result := '';
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*.mp4', faAnyFile, SR) = 0 then
    try
        repeat
          if (SR.Attr and faDirectory) = 0 then
              exit(IncludeTrailingPathDelimiter(ADir) + SR.Name);
        until FindNext(SR) <> 0;
    finally
        FindClose(SR);
    end;
end;

function Exe_Dir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

{ Prefix of every file this executable reads or writes: its own name plus an
  underscore.  <exe>_data.mp4, <exe>_screen.png and <exe>_run.log can therefore
  sit in one folder with the other demos without a single collision. }
function File_Prefix: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_';
end;

function Has_Dir_Part(const S: string): Boolean;
begin
  Result := (Pos('\', S) > 0) or (Pos('/', S) > 0);
end;

function Is_Absolute(const S: string): Boolean;
begin
  Result := False;
  if S = '' then
      exit;
  if (Length(S) >= 2) and (S[2] = ':') then
      exit(True);                                   { <drive>:\... }
  if (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\') then
      exit(True);                                   { \\server\share }
  if S[1] = '\' then
      exit(True);                                   { \folder on the current drive }
end;

{ A folder counts as a data root when it holds at least one clip in media\.
  Testing for a clip rather than for the folder means a stale path in an ini -
  the one a copied demo drags along - is simply skipped instead of failing. }
function Is_Data_Root(const ADir: string): Boolean;
begin
  Result := (ADir <> '') and DirectoryExists(ADir) and
            (First_Media_In(IncludeTrailingPathDelimiter(ADir) + 'media') <> '');
end;

var
  GData_Root: string = '';
  GData_Root_Done: Boolean = False;

{ Where the clips and the run folders live. Nothing absolute is compiled in and
  nothing absolute is required in the ini, because this demo is meant to be
  copied around. The root is looked for in this order:

    1  --data=<dir> on the command line
    2  SEEKINDEX_DATA in the environment
    3  dataroot= in the ini beside the exe (relative to the exe folder)
    4  <exe>\data\seek_index, then <exe>\seek_index - a copy carrying its clips
    5  walking up from the exe folder: <up>\ffmpeg\ffmpeg_test\seek_index, then
       <up>\seek_index - a demo sitting inside the library tree

  An empty result is a real answer: no clips anywhere near, and the page says so
  instead of pretending to measure. }
function Find_Data_Root: string;
var
  I: Integer;
  Dir, Up, Next: string;

  function Try_Root(const ADir: string): Boolean;
  begin
    Result := Is_Data_Root(ADir);
    if Result then
        GData_Root := ExcludeTrailingPathDelimiter(ADir);
  end;

begin
  if GData_Root_Done then
      exit(GData_Root);
  GData_Root_Done := True;
  GData_Root := '';

  if Try_Root(Resolve_Path(Switch_Value('--data'))) then
      exit(GData_Root);
  if Try_Root(Resolve_Path(GetEnvironmentVariable('SEEKINDEX_DATA'))) then
      exit(GData_Root);
  if Try_Root(Resolve_Path(Ini_Value('dataroot'))) then
      exit(GData_Root);
  if Try_Root(Exe_Dir + 'data\seek_index') then
      exit(GData_Root);
  if Try_Root(Exe_Dir + 'seek_index') then
      exit(GData_Root);

  Dir := Exe_Dir;
  for I := 0 to 7 do
    begin
      Up := ExcludeTrailingPathDelimiter(Dir);
      if Up = '' then
          break;
      if Try_Root(Up + '\ffmpeg\ffmpeg_test\seek_index') then
          exit(GData_Root);
      if Try_Root(Up + '\seek_index') then
          exit(GData_Root);
      Next := ExcludeTrailingPathDelimiter(ExtractFileDir(Up));
      if (Next = '') or (Next = Up) then
          break;
      Dir := IncludeTrailingPathDelimiter(Next);
    end;
  Result := GData_Root;
end;

{ ------------------------------------------------------------- the form }

function TSeekFMXForm.Has_Args: Boolean;
var
  I: Integer;
  S: string;
begin
  Result := False;
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      if (S <> '') and (S[1] <> '-') then
          exit(True);
      if (Pos('=', S) > 0) and not SameText(Copy(S, 1, Pos('=', S) - 1), '--ui') then
          exit(True);
    end;
end;

function TSeekFMXForm.Wants_Ui: Boolean;
begin
  Result := (not Has_Args) or Switch_On('--ui');
end;

procedure TSeekFMXForm.FormCreate(Sender: TObject);
begin
  FScene := TSeekScene.Create;
  FStep := StrToIntDef(Switch_Value('--step'), 1);
  if FStep < 1 then
      FStep := 1;
  FWorkDir := IncludeTrailingPathDelimiter(Resolve_Work_Dir);
  FMedia := Resolve_Media(FWorkDir);
  FNote := '';

  { The surface is declared in the .fmx; assigning here keeps every handler in
    one place and means the layout is the only thing the form file decides. }
  Surface.OnPaint := SurfacePaint;
  Surface.OnMouseDown := SurfaceMouseDown;
  Surface.OnMouseMove := SurfaceMouseMove;
  Surface.OnMouseLeave := SurfaceMouseLeave;
  Surface.OnMouseWheel := SurfaceMouseWheel;
  OnKeyDown := FormKeyDown;
  OnResize := FormResize;
  Caption := '_904  seek index  /  FMX';
  { Below this the seven cards stop holding readable text, so the window refuses
    to be dragged smaller than a size the page can actually lay out. }
  Constraints.MinWidth := 1000;
  Constraints.MinHeight := 620;
  FClock := TTimer.Create(Self);
  FClock.Interval := 30;
  FClock.OnTimer := Tick;
  FClock.Enabled := False;
  FDone := False;
end;

procedure TSeekFMXForm.FormResize(Sender: TObject);
begin
  if Surface <> nil then
      Surface.Repaint;
end;

procedure TSeekFMXForm.Bind_Engine;
begin
  { Re-bound on every paint: FMX recreates a control's canvas when the context
    is lost or the window is rebuilt, and a stale canvas draws into a dead
    surface. The interface copies the pointer, so this is cheap. }
  if FIntf = nil then
    begin
      FIntf := TDrawEngineInterface_FMX.Create;
      FEng := TDrawEngine.Create;
    end;
  FIntf.SetSurface(Surface.Canvas, Surface);
  FEng.DrawInterface := FIntf;
  FEng.SetSize;
end;

procedure TSeekFMXForm.Report(const AWhere, AMsg: string);
var
  Dir, Path: string;
  SL: TStringList;
begin
  { A crash in a paint or a timer callback would otherwise only reach a dialog
    nobody is watching, which is useless when the run is unattended. }
  Dir := FWorkDir;
  if Dir = '' then
      Dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  Path := Dir + File_Prefix + 'crash.log';
  SL := TStringList.Create;
  try
      if FileExists(Path) then
          SL.LoadFromFile(Path);
      SL.Add(Format('%s  %s  %s', [FormatDateTime('hh:nn:ss', Now), AWhere, AMsg]));
      SL.SaveToFile(Path);
  finally
      SL.Free;
  end;
end;

procedure TSeekFMXForm.SurfacePaint(Sender: TObject; Canvas: TCanvas);
var
  W, H: Single;
  SW: TStopwatch;
begin
  if (FScene = nil) or (Surface = nil) then
      exit;
  W := Surface.Width;
  H := Surface.Height;
  if (W < 32) or (H < 32) then
      exit;
  SW := TStopwatch.StartNew;
  try
      Bind_Engine;
      FEng.ViewOptions := [];
      FScene.Render(FEng, W, H);
      { Deep pipelines queue the whole page and present once; without this call
        the canvas shows whatever was there before. }
      FEng.Flush;
  except
      on E: Exception do
        begin
          Report('paint', E.ClassName + ': ' + E.Message);
          exit;
        end;
  end;
  SW.Stop;
  FLastPaint_Ms := SW.Elapsed.TotalMilliseconds;
  Inc(FPaint_Count);
end;

procedure TSeekFMXForm.Tick(Sender: TObject);
begin
  if FPending then
    begin
      FPending := False;
      Open_Media(FMedia);
      exit;
    end;
  if (FLab = nil) or FDone then
      exit;
  try
      Advance;
  except
      on E: Exception do
        begin
          Report('tick', E.ClassName + ': ' + E.Message);
          FClock.Enabled := False;
          exit;
        end;
  end;
  { While the certification runs there is nothing new to look at between one
    seek and the next, and a repaint costs about as much as the seek itself.
    Every third tick is enough for a bar that visibly moves and saves roughly
    two thirds of the painting over the run. }
  Inc(FTick_Count);
  if FDone or ((FTick_Count mod 3) = 0) then
      Surface.Repaint;
end;

{ One tick of the measurement: keep working until the tick has spent its budget,
  then let the interface paint. A fixed number of frames per tick would either
  be too little work on a fast clip or too long a stall on a slow one; a time
  budget is the same code at any speed. }
procedure TSeekFMXForm.Advance;
var
  SW: TStopwatch;
  Ended: Boolean;
begin
  SW := TStopwatch.StartNew;
  case FLab.Stage of
    pbScanning:
      begin
        repeat
          Ended := FLab.Scan_Slice(SCAN_SLICE);
        until Ended or (SW.ElapsedMilliseconds >= TICK_BUDGET_MS);
        if Ended and (FLab.Stage <> pbFailed) then
          begin
            FScene.Mode := pmLoading;
            FLab.Certify_Begin(FStep);
          end;
      end;
    pbCertifying:
      begin
        repeat
          Ended := FLab.Certify_Slice(CERT_SLICE);
        until Ended or (SW.ElapsedMilliseconds >= TICK_BUDGET_MS);
        if Ended then
            Seal_Run;
      end;
  end;
  if FLab.Stage = pbFailed then
    begin
      FScene.Mode := pmLive;
      if FLab.Frame_Count = 0 then
          FScene.Mode := pmEmpty;
      FNote := FLab.Error_Text;
      FDone := True;
      FClock.Enabled := False;
    end;
end;

{ The last thing that happens to a finished run: the verdict goes in the header,
  the window title stops saying "reading", and one line about the cost of a
  repaint is written so the smoothness claim can be checked later. }
procedure TSeekFMXForm.Seal_Run;
begin
  FLab.Sealed;
  FScene.Mode := pmLive;
  FNote := Format('%d frames, %d seeks tested - %s',
    [FLab.Frame_Count, FLab.Certified,
    IfThen(FLab.Stage = pbDone, 'all landed', 'MISMATCH, see the table')]);
  FScene.Note_Text := FNote;
  Caption := Format('_904  seek index  /  %s  /  %d frames  /  F1 for help',
    [ExtractFileName(FMedia), FLab.Frame_Count]);
  Log_Paint('ready');
  FDone := True;
  FClock.Enabled := False;
end;

procedure TSeekFMXForm.Note(const S: string);
begin
  FNote := S;
end;

{ Repaint cost at the size the window happens to have. Written next to the
  page so a person can confirm the interface is not the slow part. }
procedure TSeekFMXForm.Log_Paint(const ATag: string);
var
  SL: TStringList;
  Path: string;
begin
  if FWorkDir = '' then
      exit;
  Path := FWorkDir + File_Prefix + 'ui.log';
  SL := TStringList.Create;
  try
      if FileExists(Path) then
          SL.LoadFromFile(Path);
      SL.Add(Format('%s  paints=%d  last_ms=%.1f  w=%.0f  h=%.0f  sel=%d',
        [ATag, FPaint_Count, FLastPaint_Ms, Surface.Width, Surface.Height,
        FScene.Sel]));
      SL.SaveToFile(Path);
  finally
      SL.Free;
  end;
end;

function TSeekFMXForm.Resolve_Work_Dir: string;
begin
  { The folder the executable sits in, always.  It used to be "the first
    argument that is not a switch" and then a search for a data root, which
    meant a named switch value could silently become the run folder.  One
    folder, no guessing. }
  Result := Exe_Dir;
end;

{ The clip, resolved as far as the surrounding folders allow. Every step that
  fails is followed by a relative one, so an ini written on another machine does
  not stop a copied demo from finding the clip that travelled with it. }
function TSeekFMXForm.Resolve_Media(const AWorkDir: string): string;
var
  M: string;
begin
  { An explicit --media wins even when the file is missing: that failure is a
    case of its own and has to leave a page and a non-zero exit code like any
    other.  Otherwise the demo reads its own clip from beside the executable:
    <exe>_data.mp4. }
  M := Switch_Value('--media');
  if M <> '' then
    begin
      if FileExists(M) then
          exit(M);
      if FileExists(Exe_Dir + M) then
          exit(Exe_Dir + M);
      exit(M);                        { the caller gets told what it asked for }
    end;

  { One fixture, one name, one folder.  A missing file is not papered over:
    the path is handed back so the empty page prints what it looked for. }
  Result := Exe_Dir + File_Prefix + 'data.mp4';
end;

procedure TSeekFMXForm.Open_Media(const APath: string);
begin
  if not FileExists(APath) then
    begin
      ShowMessage('There is no such file:'#13#10 + APath);
      exit;
    end;
  FMedia := APath;
  FreeAndNil(FLab);
  FLab := TPB_Lab.Create(FMedia);
  if not FLab.Open then
    begin
      FScene.Set_Lab(FLab);
      FScene.Mode := pmEmpty;
      Note(FLab.Error_Text);
      Surface.Repaint;
      exit;
    end;
  FScene.Set_Lab(FLab);
  FScene.Mode := pmLoading;
  FScene.Note_Text := '';
  FHelp := False;
  Caption := Format('_904  seek index  /  reading %s', [ExtractFileName(FMedia)]);
  FLab.Scan_Begin(THUMB_W, THUMB_H);
  FClock.Enabled := True;
  Surface.Repaint;
end;

procedure TSeekFMXForm.Begin_Live;
begin
  { The window goes up first and the reading starts on the first clock tick, not
    here: eight seconds of measurement behind an invisible window is the defect
    the previous build of this demo had to fix, and it does not come back. }
  FPending := True;
  if FClock <> nil then
      FClock.Enabled := True;
end;

procedure TSeekFMXForm.Select_Frame(AFrame: Integer);
begin
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
      exit;
  FScene.Sel := Clamp_I(AFrame, 0, FLab.Frame_Count - 1);
  Surface.Repaint;
end;

procedure TSeekFMXForm.Step_Frame(ADelta: Integer);
begin
  Select_Frame(FScene.Sel + ADelta);
end;

function TSeekFMXForm.Selected_Key_Ordinal: Integer;
var
  I: Integer;
begin
  Result := -1;
  if FLab = nil then
      exit;
  for I := 0 to FLab.Key_Count - 1 do
    if FLab.Key_Frame(I) <= FScene.Sel then
        Result := I;
end;

procedure TSeekFMXForm.Step_Key(ADir: Integer);
var
  I, Best: Integer;
begin
  if FLab = nil then
      exit;
  Best := FScene.Sel;
  if ADir > 0 then
    begin
      for I := 0 to FLab.Key_Count - 1 do
        if FLab.Key_Frame(I) > FScene.Sel then
          begin
            Best := FLab.Key_Frame(I);
            Break;
          end;
    end
  else
    begin
      for I := 0 to FLab.Key_Count - 1 do
        if FLab.Key_Frame(I) < FScene.Sel then
            Best := FLab.Key_Frame(I);
    end;
  Select_Frame(Best);
end;

procedure TSeekFMXForm.Open_Clip;
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(nil);
  try
      Dlg.Title := 'Pick a clip to certify';
      Dlg.Filter := 'Video|*.mp4;*.mov;*.m4v;*.mkv;*.avi;*.ts;*.webm|All files|*.*';
      if FLab <> nil then
          Dlg.InitialDir := ExtractFilePath(FMedia);
      if Dlg.Execute then
          Open_Media(Dlg.FileName);
  finally
      Dlg.Free;
  end;
end;

procedure TSeekFMXForm.Rescan;
begin
  Open_Media(FMedia);
end;

procedure TSeekFMXForm.FormKeyDown(Sender: TObject; var Key: Word;
  var KeyChar: Char; Shift: TShiftState);
var
  Ch: Char;
  Handled: Boolean;

  procedure Toggle_Guide;
  begin
    FHelp := not FHelp;
    if FHelp then
        FScene.Mode := pmHelp
    else if (FLab = nil) or (FLab.Frame_Count <= 0) then
        FScene.Mode := pmEmpty
    else
        FScene.Mode := pmLive;
    Surface.Repaint;
  end;

begin
  { FMX delivers a letter as a character with Key = 0, and delivers arrows and
    function keys with KeyChar = #0. Both have to be accepted or half the
    shortcuts are dead - and both are cleared afterwards so the same press does
    not arrive twice. }
  Ch := UpCase(KeyChar);
  { A letter arrives as a key press and again as a character; one press must not
    fire a shortcut twice. Arrows are left alone because holding one down is a
    legitimate repeat. }
  if Ch <> #0 then
    begin
      if (Ch = FLast_Ch) and (TThread.GetTickCount - FLast_Ch_Ms < 200) then
        begin
          Key := 0;
          KeyChar := #0;
          exit;
        end;
      FLast_Ch := Ch;
      FLast_Ch_Ms := TThread.GetTickCount;
    end;
  Handled := True;
  case Key of
    vkF1:
      Toggle_Guide;
    vkEscape:
      begin
        if not FHelp then
            Handled := False
        else
          begin
            FHelp := False;
            FScene.Mode := pmLive;
            Surface.Repaint;
          end;
      end;
    vkLeft:
      Step_Frame(-1);
    vkRight:
      Step_Frame(1);
    vkHome:
      Select_Frame(0);
    vkEnd:
      begin
        if FLab <> nil then
            Select_Frame(FLab.Frame_Count - 1);
      end;
  else
    case Ch of
      'H':
        Toggle_Guide;
      'O':
        Open_Clip;
      'R':
        Rescan;
      'S':
        Save_Page_File;
      'N':
        Step_Key(1);
      'P':
        Step_Key(-1);
    else
      Handled := False;
    end;
  end;
  if Handled then
    begin
      Key := 0;
      KeyChar := #0;
    end;
end;

procedure TSeekFMXForm.SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
var
  F: Integer;
begin
  if Button <> TMouseButton.mbLeft then
      exit;
  F := FScene.Hit_Cell(X, Y);
  if F >= 0 then
    begin
      Select_Frame(F);
      exit;
    end;
  F := FScene.Hit_Timeline(X, Y);
  if F >= 0 then
      Select_Frame(F);
end;

procedure TSeekFMXForm.SurfaceMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Single);
var
  Cell: Integer;
  Over_Time: Boolean;
  Changed: Boolean;
begin
  Cell := FScene.Hit_Cell(X, Y);
  Over_Time := FScene.Hit_Timeline(X, Y) >= 0;
  Changed := (Cell <> FScene.Hover_Cell) or (Over_Time <> FScene.Hover_Time);
  if not Changed then
      exit;
  FScene.Hover_Cell := Cell;
  FScene.Hover_Time := Over_Time;
  if (Cell >= 0) or Over_Time then
      Surface.Cursor := crHandPoint
  else
      Surface.Cursor := crDefault;
  Surface.Repaint;
end;

procedure TSeekFMXForm.SurfaceMouseLeave(Sender: TObject);
begin
  if (FScene.Hover_Cell < 0) and (not FScene.Hover_Time) then
      exit;
  FScene.Hover_Cell := -1;
  FScene.Hover_Time := False;
  Surface.Repaint;
end;

procedure TSeekFMXForm.SurfaceMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; var Handled: Boolean);
begin
  if WheelDelta > 0 then
      Step_Frame(-1)
  else if WheelDelta < 0 then
      Step_Frame(1);
  Handled := True;
end;

{ ------------------------------------------------------------- output }

procedure TSeekFMXForm.Count_Failures;
begin
  FFailures := 0;
  if FLab = nil then
    begin
      Inc(FFailures);
      exit;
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

function TSeekFMXForm.Render_Still(const APath: string; const AW, AH: Integer): Boolean;
var
  Bmp: TBitmap;
  Intf: TDrawEngineInterface_FMX;
  Eng: TDrawEngine;
begin
  Result := False;
  Bmp := TBitmap.Create;
  Intf := TDrawEngineInterface_FMX.Create;
  Eng := TDrawEngine.Create;
  try
      Bmp.SetSize(AW, AH);
      Bmp.Canvas.Font.Family := 'Segoe UI';
      Bmp.Canvas.Font.Size := 14;
      Intf.SetSurface(Bmp.Canvas, Bmp);
      Eng.DrawInterface := Intf;
      Eng.SetSize;
      Eng.ViewOptions := [];
      FScene.Render(Eng, AW, AH);
      Eng.Flush;
      ForceDirectories(ExtractFilePath(APath));
      Bmp.SaveToFile(APath);
      Result := FileExists(APath);
  finally
      Eng.Free;
      Intf.Free;
      Bmp.Free;
  end;
end;

procedure TSeekFMXForm.Write_Status(const APath: string);
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
      if FLab <> nil then
        for I := 0 to FLab.Log_Lines.Count - 1 do
            SL.Add(FLab.Log_Lines[I]);
      SL.Add(Format('page       %s  %dx%d', [APath, PAGE_W, PAGE_H]));
      if FileExists(APath) then
          SL.Add('check screen.png exists')
      else
        begin
          Inc(FFailures);
          SL.Add('check screen.png missing');
        end;
      SL.Add(Format('failures   %d', [FFailures]));
      { One log, one name: <exe>_run.log beside the executable.  The page used
        to be accompanied by a second file named after it, which left a stray
        _screen.log next to the exe for no reader. }
      SL.SaveToFile(IncludeTrailingPathDelimiter(ExtractFilePath(APath)) + File_Prefix + 'run.log');
  finally
      SL.Free;
  end;
end;

procedure TSeekFMXForm.Save_Page_File;
var
  Path: string;
  W, H: Integer;
begin
  { The saved page follows the window, so the file proves the page re-laid out
    at the size on screen instead of a 1600 x 900 picture being stretched. The
    unattended run is the one that always uses 1600 x 900. }
  W := Round(Surface.Width);
  H := Round(Surface.Height);
  if (W < 320) or (H < 200) then
    begin
      W := PAGE_W;
      H := PAGE_H;
    end;
  Path := FWorkDir + File_Prefix + 'screen.png';
  if Render_Still(Path, W, H) then
      Note(Format('wrote %s  %dx%d', [Path, W, H]))
  else
      Note('could not write ' + Path);
  Log_Paint('save');
  Surface.Repaint;
end;

{ The unattended run. It uses the blocking engine path on purpose: nobody is
  waiting for a paint, and a run whose result depends on timer ticks would be a
  run whose result depends on the desktop. }
function TSeekFMXForm.Run_Capture: Boolean;
var
  Page: string;
  Work: string;
  Sel: Integer;
  T0: TStopwatch;
begin
  Result := True;
  Work := FWorkDir;
  ForceDirectories(Work);
  Page := Work + File_Prefix + 'screen.png';
  DeleteFile(Page);
  DeleteFile(Work + File_Prefix + 'run.log');

  T0 := TStopwatch.StartNew;
  FLab := TPB_Lab.Create(FMedia);
  FLab.Run_All(FStep, THUMB_W, THUMB_H);
  T0.Stop;
  FLab.Log_Lines.Add(Format('pb:run media=%s step=%d lab_ms=%d',
    [FMedia, FStep, T0.ElapsedMilliseconds]));

  Sel := Clamp_I(StrToIntDef(Switch_Value('--sel'), 0), 0, Max(0, FLab.Frame_Count - 1));
  FScene.Set_Lab(FLab);
  FScene.Sel := Sel;

  if Switch_Value('--page') = 'help' then
      FScene.Mode := pmHelp
  else if Switch_Value('--page') = 'busy' then
    begin
      { The busy page is what a launch looks like before the measurement has
        started, so the scene must not be holding the finished lab while it is
        drawn. }
      FScene.Set_Lab(nil);
      FScene.Mode := pmLoading;
    end
  else if (FLab.Frame_Count <= 0) or (FLab.Stage = pbFailed) then
      FScene.Mode := pmEmpty
  else
      FScene.Mode := pmLive;
  if Switch_On('--help') then
      FScene.Mode := pmHelp;

  { Write_Status owns the screen.png check, so a render failure is counted once. }
  Count_Failures;
  Render_Still(Page, PAGE_W, PAGE_H);
  Write_Status(Page);
end;

end.
