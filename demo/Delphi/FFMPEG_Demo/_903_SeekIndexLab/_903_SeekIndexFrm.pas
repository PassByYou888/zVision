unit _903_SeekIndexFrm;

{
  THE PAGE
  ========

  One form and one fixed sequence, so an unattended run is the same as a
  supervised one:

    1. the lab opens the file, scans it once in order and records the truth
       table (time, key flag, picture type, luma sum, one thumbnail per frame),
       then seeks to every frame by its own timestamp and compares;
    2. this page is drawn at 1600 x 900 by Z.DrawEngine through
       TDrawEngineInterface_VCL - the same rasteriser the frames went through,
       not GDI on the form's canvas;
    3. the page and the numbers are written next to the media, and the process
       exits with the number of failed checks.

  The page is also the interaction: clicking a contact sheet tile or a timeline
  column selects that frame, and every card below then describes the selected
  frame from the tables that were already measured. Nothing is re-decoded to
  paint, so a page cannot disagree with the report.

  COMMAND LINE
  ------------
    <work dir>          positional, optional; default is "seek_index" next to
                        the exe, or the workdir= line of _903_SeekIndexLab.ini
                        which sits beside the exe
    --media=<path>      the file to certify; when absent the demo looks for
                        <work dir>/media/gop30_b3.mp4, then any *.mp4 there,
                        then the media= line of the ini
    --step=<n>          certify every Nth frame, default 1 (every frame)
    --sel=<n>           start with frame n selected, default 0; the same
                        selection a click makes, so a page can be rendered for
                        any frame without a person at the keyboard
    --ui                open the window even though arguments were given
    --help              draw the guide over the page (F1 does the same while
                        the window is open)

  With no arguments the window opens on the clip the ini names. With any
  argument the run is unattended: it writes <exe>_screen.png and <exe>_run.log into the folder beside the exe,
  work directory and exits with the failure count.

  IN THE WINDOW
  -------------
    click a tile / the timeline   select that frame
    LEFT / RIGHT / wheel          one frame
    N / P                         one keyframe
    HOME / END                    first / last frame
    O  R  S                       open a clip, rescan, save <exe>_screen.png
    F1 / ESC                      the guide
}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Variants,
  System.Math, System.StrUtils, System.Diagnostics,
  Vcl.Graphics, Vcl.Imaging.pngimage, Vcl.Controls, Vcl.Forms, Vcl.ExtCtrls,
  Vcl.Dialogs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.MemoryRaster, Z.MemoryStream,
  Z.Geometry2D, Z.DrawEngine, Z.DrawEngine.VCL, Z.FFMPEG,
  _903_SeekIndex.Engine;

const
  PAGE_W = 1600;
  PAGE_H = 900;
  { The scan pass keeps one raster per frame at this size. Thumbnails exist so
    that the contact sheet and the selected frame card can be drawn without a
    second decode pass; 192x108 is the largest that still fits 600 frames in a
    sane amount of memory. }
  THUMB_W = 192;
  THUMB_H = 108;
  SHEET_CELLS = 12;

type
  { The page surface. A windowed control with its own device context, unlike a
    TPaintBox (which paints through its parent) and unlike the form itself:
    both of those accept every blit and show a blank client, which is the white
    window this family of demos had before the surface was introduced.
    csOpaque stops VCL erasing the background under the page. }
  TLabSurface = class(TCustomControl)
  public
    On_Paint: TNotifyEvent;
    constructor Create(AOwner: TComponent); override;
  protected
    procedure Paint; override;
  end;

  TSeekIndexForm = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormPaint(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Host_Paint(Sender: TObject);
    procedure Host_MouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure Host_MouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure Ui_Tick(Sender: TObject);
  private
    FLab: TPB_Lab;
    FHost: TLabSurface;
    FTick: TTimer;
    FStart: TTimer;
    FBusy: Boolean;
    FPage: TBitmap;
    FLog: TStringList;
    FWorkDir: string;
    FMedia: string;
    FCertStep: Integer;
    FFailures: Integer;
    FDone: Boolean;
    FInteractive: Boolean;
    FSel: Integer;
    FScale: Single;
    FOffX, FOffY: Single;
    { Contact sheet geometry, kept from the last paint so a click can be routed
      back to the keyframe under the pointer. }
    FCell: array [0 .. SHEET_CELLS - 1] of TDERect;
    FCellKey: array [0 .. SHEET_CELLS - 1] of Integer;
    FCellCount: Integer;
    FTimeRect: TDERect;
    FHelp: Boolean;
    FNote: string;
    FNoteAt: Cardinal;

    procedure Run_Lab;
    procedure Apply_Sel;
    procedure Kickoff_Timer(Sender: TObject);
    procedure Load_Media(const APath: string);
    procedure Rescan;
    procedure Open_Clip;
    procedure Note(const S: string);
    procedure Count_Failures;
    procedure Write_Status;
    procedure Render_To_Bitmap(ABmp: TBitmap);
    procedure Save_Page(const APath: string);
    procedure Reload_Page;

    procedure Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Footer(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Busy(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Empty(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Help(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Card(Eng: TDrawEngine; const R: TDERect; const ATitle: string;
      AAccent: TDEColor);
    procedure Draw_Index_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Sheet_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Timeline_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Log_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Cert_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Gop_Card(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Selected_Card(Eng: TDrawEngine; const R: TDERect);

    function Selected_Key_Ordinal: Integer;
    procedure Select_Frame(AFrame: Integer);
    procedure Step_Frame(ADelta: Integer);
    procedure Step_Key(ADir: Integer);
  public
    property Failures: Integer read FFailures;
  end;

var
  SeekIndexForm: TSeekIndexForm;

implementation

{$R *.dfm}

const
  PB_LOG_SHOWN = 8;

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
  "--media" ambiguous with the positional work directory. }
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

{ The demo has to be usable from a double click, and the data root cannot be
  compiled in - these demos keep zero absolute paths in source. It lives in a
  two-line ini next to the exe (_903_SeekIndexLab.ini, copied there by
  tools\build.ps1), so the same binary follows the folder it is shipped with. }
function Ini_Path: string;
begin
  Result := ChangeFileExt(ParamStr(0), '.ini');
end;

function Ini_Value(const AKey: string): string;
var
  sl: TStringList;
  i, p: Integer;
  s: string;
begin
  Result := '';
  if not FileExists(Ini_Path) then
      Exit;
  sl := TStringList.Create;
  try
      sl.LoadFromFile(Ini_Path);
      for i := 0 to sl.Count - 1 do
        begin
          s := Trim(sl[i]);
          if (s = '') or (s[1] = ';') or (s[1] = '#') then
              Continue;
          p := Pos('=', s);
          if (p > 0) and (LowerCase(Trim(Copy(s, 1, p - 1))) = LowerCase(AKey)) then
              Exit(Trim(Copy(s, p + 1, MaxInt)));
        end;
  finally
      sl.Free;
  end;
end;

{ A path in the ini may be absolute or relative. A relative one is taken from the
  exe folder, so an exe, its config and a data file can be copied together and
  still find each other. }
function Resolve_Path(const s: string): string;
begin
  Result := s;
  if s = '' then
      Exit;
  if (Length(s) >= 2) and (s[2] = ':') then
      Exit;
  if (Length(s) >= 2) and (s[1] = '\') and (s[2] = '\') then
      Exit;
  if s[1] = '\' then
      Exit;
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + s;
end;

function First_Media_In(const ADir: string): string;
var
  sr: TSearchRec;
begin
  Result := '';
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*.mp4', faAnyFile, sr) = 0 then
    try
        repeat
          if (sr.Attr and faDirectory) = 0 then
              Exit(IncludeTrailingPathDelimiter(ADir) + sr.Name);
        until FindNext(sr) <> 0;
    finally
        FindClose(sr);
    end;
end;

function Exe_Dir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

{ Prefix of every file this executable reads or writes: its own name plus an
  underscore, so <exe>_data.mp4, <exe>_screen.png and <exe>_run.log can share a
  folder with other demos without any of them colliding. }
function File_Prefix: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_';
end;

function Has_Dir_Part(const s: string): Boolean;
begin
  Result := (Pos('\', s) > 0) or (Pos('/', s) > 0);
end;

function Is_Absolute(const s: string): Boolean;
begin
  Result := False;
  if s = '' then
      Exit;
  if (Length(s) >= 2) and (s[2] = ':') then
      Exit(True);
  if (Length(s) >= 2) and (s[1] = '\') and (s[2] = '\') then
      Exit(True);
  if s[1] = '\' then
      Exit(True);
end;

{ A folder counts as a data root when it holds at least one clip in media\. A
  stale path left in an ini by an earlier machine therefore gets skipped instead
  of failing the run. }
function Is_Data_Root(const ADir: string): Boolean;
begin
  Result := (ADir <> '') and DirectoryExists(ADir) and
            (First_Media_In(IncludeTrailingPathDelimiter(ADir) + 'media') <> '');
end;

var
  GData_Root: string = '';
  GData_Root_Done: Boolean = False;

{ Where the clips and the run folders live. Nothing absolute is compiled in and
  nothing absolute is needed in the ini, because this demo gets copied around.
  The root is looked for in this order:

    1  --data=<dir> on the command line
    2  SEEKINDEX_DATA in the environment
    3  dataroot= in the ini beside the exe (relative to the exe folder)
    4  <exe>\data\seek_index, then <exe>\seek_index - a copy carrying its clips
    5  walking up from the exe folder: <up>\ffmpeg\ffmpeg_test\seek_index, then
       <up>\seek_index - a demo sitting inside the library tree

  An empty answer is a real answer: no clips anywhere near, and the page says so
  rather than pretending to measure. }
function Find_Data_Root: string;
var
  i: Integer;
  dir, up, next: string;

  function Try_Root(const ADir: string): Boolean;
  begin
    Result := Is_Data_Root(ADir);
    if Result then
        GData_Root := ExcludeTrailingPathDelimiter(ADir);
  end;

begin
  if GData_Root_Done then
      Exit(GData_Root);
  GData_Root_Done := True;
  GData_Root := '';

  if Try_Root(Resolve_Path(Switch_Value('--data'))) then
      Exit(GData_Root);
  if Try_Root(Resolve_Path(GetEnvironmentVariable('SEEKINDEX_DATA'))) then
      Exit(GData_Root);
  if Try_Root(Resolve_Path(Ini_Value('dataroot'))) then
      Exit(GData_Root);
  if Try_Root(Exe_Dir + 'data\seek_index') then
      Exit(GData_Root);
  if Try_Root(Exe_Dir + 'seek_index') then
      Exit(GData_Root);

  dir := Exe_Dir;
  for i := 0 to 7 do
    begin
      up := ExcludeTrailingPathDelimiter(dir);
      if up = '' then
          Break;
      if Try_Root(up + '\ffmpeg\ffmpeg_test\seek_index') then
          Exit(GData_Root);
      if Try_Root(up + '\seek_index') then
          Exit(GData_Root);
      next := ExcludeTrailingPathDelimiter(ExtractFileDir(up));
      if (next = '') or (next = up) then
          Break;
      dir := IncludeTrailingPathDelimiter(next);
    end;
  Result := GData_Root;
end;

function Resolve_Work_Dir: string;
begin
  { The folder the executable sits in, always.  It used to be "the first
    argument that is not a switch", which silently ate the value of a named
    switch, and then fell back to a search for a data root.  One folder, no
    guessing: everything the run writes lands beside the exe. }
  Result := Exe_Dir;
end;

{ An explicit --media wins even when the file is not there: that failure is a
  case of its own (run_missing) and has to leave a page and a non-zero exit
  code like any other.  With nobody saying otherwise the demo reads its own
  clip from beside the executable: <exe>_data.mp4. }
function Resolve_Media(const AWorkDir: string): string;
var
  m: string;
begin
  m := Switch_Value('--media');
  if m <> '' then
    begin
      if FileExists(m) then
          Exit(m);
      if FileExists(Exe_Dir + m) then
          Exit(Exe_Dir + m);
      Exit(m);
    end;

  { One fixture, one name, one folder.  A missing file is not papered over: the
    path is handed back so the empty page prints exactly what it looked for. }
  Result := Exe_Dir + File_Prefix + 'data.mp4';
end;

function Wants_Ui: Boolean;
begin
  Result := (ParamCount = 0) or Switch_On('--ui');
end;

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

constructor TLabSurface.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Color := clBlack;
end;

procedure TLabSurface.Paint;
begin
  if Assigned(On_Paint) then
      On_Paint(Self);
end;

procedure TSeekIndexForm.FormCreate(Sender: TObject);
begin
  FLog := TStringList.Create;
  FPage := TBitmap.Create;
  FPage.PixelFormat := pf32bit;
  FPage.SetSize(PAGE_W, PAGE_H);

  FWorkDir := IncludeTrailingPathDelimiter(Resolve_Work_Dir);
  ForceDirectories(FWorkDir);
  FMedia := Resolve_Media(FWorkDir);
  FCertStep := StrToIntDef(Switch_Value('--step'), 1);
  if FCertStep < 1 then
      FCertStep := 1;
  FSel := 0;
  { --help opens the guide instead of the panels, in the window or in the
    written page - the only way to measure that layout without eyes. }
  FHelp := Switch_On('--help');
  { --busy writes the page that is on screen during the scan, which is
    otherwise impossible to look at: it exists for a few seconds, before any
    keypress is worth sending. Same diagnostic trick as --help. }
  FBusy := Switch_On('--busy');
  FNote := '';
  FCellCount := 0;
  FInteractive := Wants_Ui;

  Caption := '_903  seek index  /  random access certification';
  Position := poScreenCenter;
  { Both handlers are assigned here rather than in a .dfm: the whole form is
    built in code, and an event that only exists in a dfm is exactly how the
    first build ran and wrote nothing - the unattended path never had OnShow
    bound, so FormShow never fired. }
  OnShow := FormShow;
  OnPaint := FormPaint;
  if FInteractive then
    begin
      ClientWidth := PAGE_W;
      ClientHeight := PAGE_H;
      Constraints.MinWidth := 1000;
      Constraints.MinHeight := 560;
      KeyPreview := True;
      { No VCL double buffering: it hands the paint handler a memory device
        context that accepts every blit and never presents. }
      DoubleBuffered := False;
      OnResize := FormResize;
      OnDestroy := FormDestroy;
      OnKeyDown := FormKeyDown;

      FHost := TLabSurface.Create(Self);
      FHost.Parent := Self;
      FHost.Align := alClient;
      FHost.On_Paint := Host_Paint;
      FHost.OnMouseDown := Host_MouseDown;
      FHost.OnMouseWheel := Host_MouseWheel;

      FTick := TTimer.Create(Self);
      FTick.Interval := 200;
      FTick.OnTimer := Ui_Tick;
      FTick.Enabled := True;
    end
  else
    begin
      ClientWidth := PAGE_W;
      ClientHeight := PAGE_H;
    end;
end;

procedure TSeekIndexForm.FormShow(Sender: TObject);
begin
  if FDone then
      Exit;
  FDone := True;

  if FInteractive then
    begin
      { Scanning the clip and certifying all 300 frames takes about eight
        seconds. Doing that inside OnShow kept the window off screen until it
        finished - a double click produced nothing at all for eight seconds,
        which is indistinguishable from a broken program. Paint a page that
        says what is happening, then do the work from the message loop. }
      FBusy := True;
      Reload_Page;
      FStart := TTimer.Create(Self);
      FStart.Interval := 120;
      FStart.OnTimer := Kickoff_Timer;
      Exit;
    end;

  Run_Lab;
  Apply_Sel;
  Reload_Page;
  Save_Page(FWorkDir + File_Prefix + 'screen.png');
  Write_Status;
  { The exit code is the failure count, which is what the runner reads; the
    window has already served its purpose, so the process ends here instead of
    walking a message loop nobody is watching. }
  Halt(FFailures);
end;

procedure TSeekIndexForm.Apply_Sel;
begin
  if Switch_Value('--sel') <> '' then
      FSel := Clamp_I(StrToIntDef(Switch_Value('--sel'), 0), 0,
        Max(0, FLab.Frame_Count - 1));
end;

procedure TSeekIndexForm.Kickoff_Timer(Sender: TObject);
begin
  FreeAndNil(FStart);
  FBusy := False;
  Screen.Cursor := crHourGlass;
  try
      Run_Lab;
      Apply_Sel;
      if FLab.Frame_Count > 0 then
        begin
          Caption := Format('_903  seek index  /  %s  /  %d frames, %d keyframes  /  F1 for help',
            [ExtractFileName(FMedia), FLab.Frame_Count, FLab.Key_Count]);
          Note(Format('%d frames, %d seeks tested - every panel is live now',
            [FLab.Frame_Count, FLab.Certified]));
        end
      else
        begin
          Caption := '_903  seek index  /  no clip loaded  /  press O, or F1 for help';
          Note('nothing decoded - press O to pick a clip, F1 for the guide');
        end;
  finally
      Screen.Cursor := crDefault;
  end;
  Reload_Page;
end;

procedure TSeekIndexForm.Run_Lab;
var
  sw: TStopwatch;
begin
  FLab := TPB_Lab.Create(FMedia);
  sw := TStopwatch.StartNew;
  FLab.Run_All(FCertStep, THUMB_W, THUMB_H);
  sw.Stop;
  FLog.AddStrings(FLab.Log_Lines);
  FLog.Add(Format('pb:run media=%s step=%d lab_ms=%d',
    [FMedia, FCertStep, sw.ElapsedMilliseconds]));
  Count_Failures;
end;

procedure TSeekIndexForm.Note(const S: string);
begin
  FNote := S;
  FNoteAt := GetTickCount;
end;

{ Swapping the clip from inside the window goes through exactly the same
  Run_Lab the command line uses, so what you see after opening a file is what
  the unattended run would have written. }
procedure TSeekIndexForm.Load_Media(const APath: string);
begin
  if not FileExists(APath) then
    begin
      MessageDlg('There is no such file:'#13#10 + APath, mtWarning, [mbOK], 0);
      Exit;
    end;
  Screen.Cursor := crHourGlass;
  try
      FMedia := APath;
      FSel := 0;
      FHelp := False;
      FLog.Clear;
      FreeAndNil(FLab);
      Run_Lab;
      if FLab.Frame_Count > 0 then
          Caption := Format('_903  seek index  /  %s  /  %d frames, %d keyframes  /  F1 for help',
            [ExtractFileName(FMedia), FLab.Frame_Count, FLab.Key_Count])
      else
          Caption := '_903  seek index  /  could not decode that file  /  F1 for help';
      Note(Format('%s: %d frames, %d seeks tested',
        [ExtractFileName(FMedia), FLab.Frame_Count, FLab.Certified]));
      Reload_Page;
  finally
      Screen.Cursor := crDefault;
  end;
end;

procedure TSeekIndexForm.Rescan;
begin
  Load_Media(FMedia);
end;

procedure TSeekIndexForm.Open_Clip;
var
  dlg: TOpenDialog;
begin
  dlg := TOpenDialog.Create(nil);
  try
      dlg.Title := 'Pick a clip to certify';
      dlg.Filter := 'Video|*.mp4;*.mov;*.m4v;*.mkv;*.avi;*.ts;*.webm|All files|*.*';
      if FLab.Frame_Count > 0 then
          dlg.InitialDir := ExtractFilePath(FMedia);
      if dlg.Execute then
          Load_Media(dlg.FileName);
  finally
      dlg.Free;
  end;
end;

procedure TSeekIndexForm.Count_Failures;
begin
  FFailures := 0;
  if FLab.Stage <> pbDone then
    begin
      Inc(FFailures);
      FLog.Add('check stage=failed');
    end;
  if FLab.Frame_Count <= 0 then
    begin
      Inc(FFailures);
      FLog.Add('check no frames');
    end;
  if FLab.Matched <> FLab.Certified then
    begin
      Inc(FFailures);
      FLog.Add(Format('check mismatch certified=%d match=%d', [FLab.Certified, FLab.Matched]));
    end;
  if FLab.Thumbs_Kept and (FLab.Thumb(0) = nil) then
    begin
      Inc(FFailures);
      FLog.Add('check thumbnails announced but missing');
    end;
end;

procedure TSeekIndexForm.Write_Status;
begin
  FLog.Add(Format('page       %s  %dx%d', [FWorkDir + File_Prefix + 'screen.png', PAGE_W, PAGE_H]));
  if FileExists(FWorkDir + File_Prefix + 'screen.png') then
      FLog.Add('check screen.png exists')
  else
    begin
      Inc(FFailures);
      FLog.Add('check screen.png missing');
    end;
  FLog.Add(Format('failures   %d', [FFailures]));
  FLog.SaveToFile(FWorkDir + File_Prefix + 'run.log');
end;

procedure TSeekIndexForm.Render_To_Bitmap(ABmp: TBitmap);
var
  Intf: TDrawEngineInterface_VCL;
  Eng: TDrawEngine;
begin
  Intf := TDrawEngineInterface_VCL.Create;
  Eng := TDrawEngine.Create;
  try
      Intf.SetSize(RectV2(0, 0, PAGE_W, PAGE_H));
      Eng.DrawInterface := Intf;
      Eng.SetSize;
      Draw_Page(Eng, PAGE_W, PAGE_H);
      { Every primitive goes into the engine's command queue; nothing reaches
        the interface's raster until Flush executes it. A page copied out before
        this call is a black rectangle that still has the right size, which is
        exactly what the first run wrote. }
      Eng.Flush;
      MemoryBitmapToBitmap(Intf.Memory, ABmp);
  finally
      Eng.Free;
      Intf.Free;
  end;
end;

procedure TSeekIndexForm.Reload_Page;
begin
  Render_To_Bitmap(FPage);
  if FHost <> nil then
    begin
      FHost.Invalidate;
      { Invalidate only queues a paint. The busy page has to be on screen
        before the eight second scan starts, and the same call makes every
        arrow key land on the glass immediately instead of on the next idle. }
      if FHost.HandleAllocated then
          FHost.Update;
    end;
end;

procedure TSeekIndexForm.Save_Page(const APath: string);
var
  Png: TPngImage;
  fs: TFileStream;
begin
  Png := TPngImage.Create;
  try
      Png.Assign(FPage);
      { fmCreate truncates, so an existing page is replaced without a delete
        call first. }
      fs := TFileStream.Create(APath, fmCreate);
      try
          Png.SaveToStream(fs);
      finally
          fs.Free;
      end;
  finally
      Png.Free;
  end;
end;

procedure TSeekIndexForm.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FStart);
  FreeAndNil(FTick);
  FreeAndNil(FHost);
  FreeAndNil(FLab);
  FreeAndNil(FLog);
end;

procedure TSeekIndexForm.FormPaint(Sender: TObject);
begin
  if (FHost = nil) and (FPage <> nil) and (FPage.Width = PAGE_W) then
      Canvas.Draw(0, 0, FPage);
end;

procedure TSeekIndexForm.FormResize(Sender: TObject);
begin
  if FHost <> nil then
      FHost.Invalidate;
end;

procedure TSeekIndexForm.Ui_Tick(Sender: TObject);
begin
  if FHost <> nil then
      FHost.Invalidate;
end;

{ The page is blitted into the surface at the largest scale that fits, with the
  remaining area left black. The scale is stored so a click can be mapped back
  into page coordinates - hit tests run against the layout, not against the
  window. }
procedure TSeekIndexForm.Host_Paint(Sender: TObject);
var
  w, h, dw, dh: Single;
begin
  if (FPage = nil) or (FHost = nil) then
      Exit;
  w := FHost.ClientWidth;
  h := FHost.ClientHeight;
  if (w < 8) or (h < 8) then
      Exit;
  FScale := Min(w / PAGE_W, h / PAGE_H);
  dw := PAGE_W * FScale;
  dh := PAGE_H * FScale;
  FOffX := (w - dw) / 2;
  FOffY := (h - dh) / 2;
  FHost.Canvas.StretchDraw(Rect(Trunc(FOffX), Trunc(FOffY),
    Trunc(FOffX + dw), Trunc(FOffY + dh)), FPage);
end;

procedure TSeekIndexForm.Host_MouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  px, py: Single;
  i, f, n: Integer;
  span: Single;
begin
  if (Button <> mbLeft) or (FScale <= 0) or (FLab = nil) then
      Exit;
  px := (X - FOffX) / FScale;
  py := (Y - FOffY) / FScale;

  for i := 0 to FCellCount - 1 do
    if (px >= FCell[i][0, 0]) and (px <= FCell[i][1, 0]) and
      (py >= FCell[i][0, 1]) and (py <= FCell[i][1, 1]) then
      begin
        Select_Frame(FCellKey[i]);
        Exit;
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
        end;
    end;
end;

procedure TSeekIndexForm.Host_MouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  if FLab = nil then
      Exit;
  if WheelDelta > 0 then
      Step_Frame(-1)
  else if WheelDelta < 0 then
      Step_Frame(1);
  Handled := True;
end;

procedure TSeekIndexForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if not FInteractive then
      Exit;
  case Key of
    VK_F1, Ord('H'):
      begin
        FHelp := not FHelp;
        Reload_Page;
      end;
    VK_ESCAPE:
      begin
        if not FHelp then
            Exit;
        FHelp := False;
        Reload_Page;
      end;
    Ord('O'): Open_Clip;
    Ord('R'): Rescan;
    Ord('S'):
      begin
        Save_Page(FWorkDir + File_Prefix + 'screen.png');
        Note('wrote ' + FWorkDir + File_Prefix + 'screen.png');
        Reload_Page;
      end;
    VK_LEFT: Step_Frame(-1);
    VK_RIGHT: Step_Frame(1);
    VK_HOME: Select_Frame(0);
    VK_END: Select_Frame(FLab.Frame_Count - 1);
    Ord('N'): Step_Key(1);
    Ord('P'): Step_Key(-1);
  else
      Exit;
  end;
  Key := 0;
end;

procedure TSeekIndexForm.Select_Frame(AFrame: Integer);
begin
  if (FLab = nil) or (FLab.Frame_Count <= 0) or (FLab.Stage = pbIdle) then
      Exit;
  FSel := Clamp_I(AFrame, 0, FLab.Frame_Count - 1);
  Reload_Page;
end;

procedure TSeekIndexForm.Step_Frame(ADelta: Integer);
begin
  Select_Frame(FSel + ADelta);
end;

procedure TSeekIndexForm.Step_Key(ADir: Integer);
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
        if (FLab.Key_Frame(i) < FSel) then
            best := FLab.Key_Frame(i);
    end;
  Select_Frame(best);
end;

function TSeekIndexForm.Selected_Key_Ordinal: Integer;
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

{ ---------------------------------------------------------------- the page }

procedure TSeekIndexForm.Draw_Card(Eng: TDrawEngine; const R: TDERect;
  const ATitle: string; AAccent: TDEColor);
begin
  Eng.FillBox(R, DEColor(0.078, 0.094, 0.125, 1));
  Eng.FillBox(RectV2(R[0, 0], R[0, 1], R[1, 0], R[0, 1] + 3), AAccent);
  Eng.DrawText(ATitle, 10,
    RectV2(R[0, 0] + 16, R[0, 1] + 12, R[1, 0] - 12, R[0, 1] + 30),
    DEColor(0.52, 0.60, 0.71, 1), False);
end;

procedure TSeekIndexForm.Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
var
  ink, dim, faint, teal, amber, green, red, grid: TDEColor;
  x: Single;
  ok, stage_ok: Boolean;
  chip: string;
begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);
  green := DEColor(0.45, 0.88, 0.55, 1);
  red := DEColor(1.0, 0.42, 0.40, 1);
  grid := DEColor(0.062, 0.074, 0.098, 1);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));

  x := 0;
  while x < AW do
    begin
      Eng.DrawLine(Vec2(x, 0), Vec2(x, AH), grid, 1);
      Eng.DrawLine(Vec2(0, x * AH / AW), Vec2(AW, x * AH / AW), grid, 1);
      x := x + 40;
    end;

  Eng.DrawText('RANDOM ACCESS  /  SEEK CERTIFICATION', 12,
    RectV2(32, 22, AW - 32, 38), teal, False);
  Eng.DrawText('Seek to any frame, land on that frame', 30,
    RectV2(32, 40, 1000, 86), ink, False);

  stage_ok := (FLab <> nil) and (FLab.Stage = pbDone);
  ok := stage_ok and (FLab.Matched = FLab.Certified) and (FLab.Certified > 0);
  if ok then
    begin
      chip := 'EVERY SEEK LANDED ON ITS FRAME';
      Eng.DrawText(chip, 13, RectV2(AW - 560, 52, AW - 32, 74), green, False);
    end
  else if FLab <> nil then
    begin
      chip := Format('%d MISMATCH', [FLab.Certified - FLab.Matched]);
      Eng.DrawText(chip, 13, RectV2(AW - 560, 52, AW - 32, 74), red, False);
    end;

  if (FNote <> '') and (GetTickCount - FNoteAt < 6000) then
      Eng.DrawText(FNote, 12, RectV2(32, 92, AW - 32, 110), teal, False)
  else if FLab <> nil then
      Eng.DrawText(FLab.Source_Line, 12, RectV2(32, 92, AW - 32, 110), faint, False);
  Eng.DrawLine(Vec2(32, 120), Vec2(AW - 32, 120), DEColor(0.14, 0.18, 0.24, 1), 1);

  Draw_Index_Card(Eng, RectV2(32, 136, 432, 520));
  Draw_Selected_Card(Eng, RectV2(32, 532, 432, 864));
  Draw_Sheet_Card(Eng, RectV2(448, 136, 1120, 556));
  Draw_Timeline_Card(Eng, RectV2(448, 568, 1120, 700));
  Draw_Log_Card(Eng, RectV2(448, 712, 1120, 864));
  Draw_Cert_Card(Eng, RectV2(1136, 136, 1568, 556));
  Draw_Gop_Card(Eng, RectV2(1136, 568, 1568, 864));
  Draw_Footer(Eng, AW, AH);
  if FBusy then
      Draw_Busy(Eng, AW, AH)
  else if (FLab = nil) or (FLab.Frame_Count <= 0) then
      Draw_Empty(Eng, AW, AH);
  if FHelp then
      Draw_Help(Eng, AW, AH);
end;

{ The page that fills the seconds between the window appearing and the first
  verdict: without it the window is a wall of empty panels for eight seconds
  and the honest reading is that it failed. }
procedure TSeekIndexForm.Draw_Busy(Eng: TDrawEngine; const AW, AH: Integer);
var
  R: TDERect;
  ink, dim, faint, amber, teal: TDEColor;
begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.62, 0.70, 0.81, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);

  R := RectV2(368, 340, 1232, 560);
  Eng.FillBox(R, DEColor(0.070, 0.085, 0.113, 1));
  Eng.DrawBox(R, amber, 2);

  Eng.DrawText('READING THE CLIP', 24,
    RectV2(R[0, 0] + 30, R[0, 1] + 26, R[1, 0] - 30, R[0, 1] + 62), amber, False);
  Eng.DrawText(FMedia, 12,
    RectV2(R[0, 0] + 30, R[0, 1] + 70, R[1, 0] - 30, R[0, 1] + 90), dim, False);
  Eng.DrawText('decoding once in order to learn what every frame really is,', 12,
    RectV2(R[0, 0] + 30, R[0, 1] + 108, R[1, 0] - 30, R[0, 1] + 128), ink, False);
  Eng.DrawText('then seeking back to each one and comparing.', 12,
    RectV2(R[0, 0] + 30, R[0, 1] + 128, R[1, 0] - 30, R[0, 1] + 148), ink, False);
  Eng.DrawText('300 frames take about eight seconds on this machine.', 11,
    RectV2(R[0, 0] + 30, R[0, 1] + 166, R[1, 0] - 30, R[0, 1] + 184), faint, False);
  Eng.DrawText('F1  the guide, while you wait', 12,
    RectV2(R[0, 0] + 30, R[1, 1] - 34, R[1, 0] - 30, R[1, 1] - 12), teal, False);
end;

{ The key strip is always there, in the one place a person looks after the page
  has failed to explain itself: the bottom. It is drawn after the cards so a
  card that overflows cannot cover it. }
procedure TSeekIndexForm.Draw_Footer(Eng: TDrawEngine; const AW, AH: Integer);
begin
  Eng.FillBox(RectV2(32, 868, AW - 32, AH - 6), DEColor(0.062, 0.074, 0.098, 1));
  Eng.DrawText('CLICK a tile or the timeline to pick a frame     ' +
    '|     LEFT / RIGHT or the WHEEL  step one frame     ' +
    '|     N / P  next / previous keyframe     ' +
    '|     HOME / END     |     O  open a clip     R  rescan     S  save     ' +
    '|     F1  what is all this', 11,
    RectV2(44, 872, AW - 44, AH - 10), DEColor(0.62, 0.70, 0.81, 1), False);
end;

{ What the window shows when there is no picture to talk about. The panels are
  live but empty, which on its own reads as a broken program - so say what is
  missing, where it was looked for, and the three ways to move. }
procedure TSeekIndexForm.Draw_Empty(Eng: TDrawEngine; const AW, AH: Integer);
var
  R: TDERect;
  ink, dim, faint, amber, teal, red: TDEColor;
  head, why: string;
begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.62, 0.70, 0.81, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  red := DEColor(1.0, 0.42, 0.40, 1);

  R := RectV2(368, 286, 1232, 646);
  Eng.FillBox(R, DEColor(0.070, 0.085, 0.113, 1));
  Eng.DrawBox(R, amber, 2);

  Eng.DrawText('NO CLIP LOADED', 26,
    RectV2(R[0, 0] + 30, R[0, 1] + 26, R[1, 0] - 30, R[0, 1] + 66), amber, False);
  Eng.DrawText('The window is up and every panel is live - there is simply nothing to certify yet.',
    12, RectV2(R[0, 0] + 30, R[0, 1] + 74, R[1, 0] - 30, R[0, 1] + 96), ink, False);

  Eng.DrawText('LOOKED FOR', 9,
    RectV2(R[0, 0] + 30, R[0, 1] + 112, R[1, 0] - 30, R[0, 1] + 126), faint, False);
  Eng.DrawText(FMedia, 12,
    RectV2(R[0, 0] + 30, R[0, 1] + 128, R[1, 0] - 30, R[0, 1] + 148), dim, False);

  if FileExists(FMedia) then
    begin
      head := 'the file is there but nothing decoded';
      why := 'see RUN LOG for the decoder message';
    end
  else
    begin
      head := 'that folder holds the fixtures this demo was built with';
      why := 'run tools\make_fixture.ps1 once if they were cleaned away';
    end;
  Eng.DrawText(head, 11,
    RectV2(R[0, 0] + 30, R[0, 1] + 158, R[1, 0] - 30, R[0, 1] + 176), faint, False);
  Eng.DrawText(why, 11,
    RectV2(R[0, 0] + 30, R[0, 1] + 178, R[1, 0] - 30, R[0, 1] + 196), faint, False);

  Eng.DrawLine(Vec2(R[0, 0] + 30, R[0, 1] + 216), Vec2(R[1, 0] - 30, R[0, 1] + 216),
    DEColor(0.16, 0.20, 0.27, 1), 1);

  Eng.DrawText('1', 18, RectV2(R[0, 0] + 30, R[0, 1] + 232, R[0, 0] + 60, R[0, 1] + 258), teal, False);
  Eng.DrawText('press O and pick a video', 15,
    RectV2(R[0, 0] + 62, R[0, 1] + 234, R[1, 0] - 30, R[0, 1] + 258), ink, False);

  Eng.DrawText('2', 18, RectV2(R[0, 0] + 30, R[0, 1] + 268, R[0, 0] + 60, R[0, 1] + 294), teal, False);
  Eng.DrawText('or let the demo find its own fixtures: tools\open.ps1', 15,
    RectV2(R[0, 0] + 62, R[0, 1] + 270, R[1, 0] - 30, R[0, 1] + 294), ink, False);

  Eng.DrawText('3', 18, RectV2(R[0, 0] + 30, R[0, 1] + 304, R[0, 0] + 60, R[0, 1] + 330), teal, False);
  Eng.DrawText('or write the page unattended: tools\run.ps1 -Case b3', 15,
    RectV2(R[0, 0] + 62, R[0, 1] + 306, R[1, 0] - 30, R[0, 1] + 330), ink, False);

  Eng.DrawText('F1  the full guide, including what every number here means', 12,
    RectV2(R[0, 0] + 30, R[1, 1] - 34, R[1, 0] - 30, R[1, 1] - 12), teal, False);
end;

procedure TSeekIndexForm.Draw_Index_Card(Eng: TDrawEngine; const R: TDERect);
var
  dim, faint, ink, amber, teal: TDEColor;
  i, k, n, y, gop, sel_key: Integer;
  key: Integer;
  rec: TPB_Frame_Rec;
  line: string;
begin
  dim := DEColor(0.56, 0.64, 0.75, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  ink := DEColor(0.90, 0.94, 1.0, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);

  Draw_Card(Eng, R, 'KEYFRAME INDEX', amber);
  if FLab = nil then
      Exit;

  Eng.DrawText('the frames a seek can land on', 9,
    RectV2(R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - 12, R[0, 1] + 44), faint, False);

  k := FLab.Key_Count;
  { Twelve rows of 24 px fit between the sub-line and the footer; a thirteenth
    would be drawn over the frame count, which is exactly what the first layout
    did. }
  n := Min(k, 12);
  sel_key := Selected_Key_Ordinal;
  for i := 0 to n - 1 do
    begin
      key := FLab.Key_Frame(i);
      rec := FLab.Frame_Rec(key);
      y := Trunc(R[0, 1]) + 50 + i * 24;
      if (i = sel_key) then
          Eng.FillBox(RectV2(R[0, 0] + 8, y - 2, R[1, 0] - 8, y + 21),
            DEColor(0.13, 0.17, 0.23, 1));

      Eng.DrawText(Format('%.2d', [i + 1]), 10,
        RectV2(R[0, 0] + 18, y, R[0, 0] + 40, y + 20), faint, False);
      Eng.DrawText(FormatFloat('0.000', rec.Time) + ' s', 12,
        RectV2(R[0, 0] + 48, y - 1, R[0, 0] + 148, y + 19), ink, False);
      Eng.DrawText(Format('f %d', [key]), 12,
        RectV2(R[0, 0] + 160, y - 1, R[0, 0] + 248, y + 19), dim, False);

      if i + 1 < k then
          gop := FLab.Key_Frame(i + 1) - key
      else
          gop := FLab.Frame_Count - key;
      Eng.DrawText(Format('+%d', [gop]), 12,
        RectV2(R[0, 0] + 262, y - 1, R[0, 0] + 312, y + 19), faint, False);
      Eng.DrawText('I', 12, RectV2(R[0, 0] + 330, y - 1, R[1, 0] - 16, y + 19), amber, False);
    end;
  if k > n then
      Eng.DrawText(Format('+ %d more', [k - n]), 10,
        RectV2(R[0, 0] + 16, R[1, 1] - 40, R[1, 0] - 12, R[1, 1] - 28), teal, False)
  else if k = 0 then
      Eng.DrawText('no keyframe flagged by the decoder', 11,
        RectV2(R[0, 0] + 16, R[1, 1] - 40, R[1, 0] - 12, R[1, 1] - 28), faint, False);

  line := Format('%d keyframes in %d frames', [k, FLab.Frame_Count]);
  Eng.DrawText(line, 10,
    RectV2(R[0, 0] + 16, R[1, 1] - 22, R[1, 0] - 12, R[1, 1] - 10), faint, False);
end;

procedure TSeekIndexForm.Draw_Selected_Card(Eng: TDrawEngine; const R: TDERect);
var
  ink, dim, faint, amber, teal, red: TDEColor;
  rec: TPB_Frame_Rec;
  si: Integer;
  srec: TPB_Seek_Rec;
  th: TMRaster;
  pw, ph, dx, dy, dw, dh, x0, y0, py: Single;
  verdict: string;
  vc: TDEColor;
begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  red := DEColor(1.0, 0.42, 0.40, 1);

  Draw_Card(Eng, R, 'SELECTED FRAME', teal);
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
    begin
      Eng.DrawText('reading the clip...', 12,
        RectV2(R[0, 0] + 16, R[0, 1] + 48, R[1, 0] - 16, R[0, 1] + 70), faint, False);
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
      Eng.DrawPicture(th, RectV2(0, 0, th.Width, th.Height),
        RectV2(dx, dy, dx + dw, dy + dh), 1.0);
    end;
  Eng.DrawBox(RectV2(x0, y0, x0 + pw, y0 + ph), DEColor(0.24, 0.30, 0.40, 1), 1);

  { Three compact lines instead of six stacked label/value pairs: the picture
    takes 207 of the 332 px inside this card, and the first layout spent the
    rest on facts that ran 34 px past the bottom edge. }
  py := y0 + ph + 8;
  Eng.DrawText(Format('FRAME %d     T %s s     TYPE %s     KEY %s',
    [FSel, FormatFloat('0.000', rec.Time), Copy('IXPB?', Clamp_I(rec.Pic, 0, 4) + 1, 1),
    IfThen(rec.Key, 'yes', 'no')]), 12,
    RectV2(x0, py, R[1, 0] - 16, py + 15), ink, False);

  if rec.Key then
      vc := amber
  else
      vc := dim;
  Eng.DrawText('LUMA SUM  ' + PB_K(rec.Luma), 12,
    RectV2(x0, py + 24, R[1, 0] - 16, py + 39), vc, False);

  si := FLab.Seek_Index_Of(FSel);
  if si >= 0 then
    begin
      srec := FLab.Seek_Rec(si);
      if srec.Match then
        begin
          verdict := Format('SEEK TEST  match  %.1f ms', [srec.Ms]);
          vc := DEColor(0.45, 0.88, 0.55, 1);
        end
      else
        begin
          verdict := Format('SEEK TEST  MISMATCH  delta %s', [PB_K(srec.Got - srec.Want)]);
          vc := red;
        end;
    end
  else
    begin
      verdict := 'SEEK TEST  not certified at this step';
      vc := faint;
    end;
  Eng.DrawText(verdict, 12, RectV2(x0, py + 48, R[1, 0] - 16, py + 63), vc, False);
end;

procedure TSeekIndexForm.Draw_Sheet_Card(Eng: TDrawEngine; const R: TDERect);
var
  teal, faint, ink, amber, dim: TDEColor;
  i, k, key, row, col, idx: Integer;
  cw, chh, gx, gy, x0, y0: Single;
  cell: TDERect;
  th: TMRaster;
  rec: TPB_Frame_Rec;
  sel_key: Integer;
begin
  teal := DEColor(0.35, 0.85, 0.80, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  ink := DEColor(0.90, 0.94, 1.0, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);

  Draw_Card(Eng, R, 'CONTACT SHEET', teal);
  FCellCount := 0;
  if FLab = nil then
      Exit;

  Eng.DrawText('one tile per keyframe, drawn from the scan pass - no second decode',
    9, RectV2(R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - 12, R[0, 1] + 44), faint, False);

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
      FCellKey[i] := -1;
      Eng.FillBox(cell, DEColor(0.055, 0.066, 0.088, 1));

      if i < k then
        begin
          key := FLab.Key_Frame(i);
          FCellKey[i] := key;
          Inc(FCellCount);
          th := FLab.Thumb(key);
          if th <> nil then
              Eng.DrawPicture(th, RectV2(0, 0, th.Width, th.Height), cell, 1.0);
          if i = sel_key then
              Eng.DrawBox(cell, amber, 2)
          else
              Eng.DrawBox(cell, DEColor(0.20, 0.25, 0.33, 1), 1);
          rec := FLab.Frame_Rec(key);
          Eng.DrawText(Format('%.2d   f %d   %s s', [i + 1, key,
            FormatFloat('0.000', rec.Time)]), 9,
            RectV2(cell[0, 0], cell[1, 1] + 3, cell[1, 0], cell[1, 1] + 17),
            dim, False);
        end
      else
        begin
          Eng.DrawDotLineBox(cell, DEColor(0.16, 0.20, 0.27, 1), 1);
        end;
    end;

  idx := FSel;
  Eng.DrawText(Format('%d keyframes  /  selected f %d  /  %s thumbnails at %dx%d',
    [k, idx, IfThen(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count), 'no'),
    THUMB_W, THUMB_H]), 10,
    RectV2(R[0, 0] + 18, R[1, 1] - 24, R[1, 0] - 12, R[1, 1] - 8), faint, False);
  Eng.DrawText('click a tile to select', 9,
    RectV2(R[1, 0] - 200, R[1, 1] - 24, R[1, 0] - 16, R[1, 1] - 8), ink, False);
end;

procedure TSeekIndexForm.Draw_Timeline_Card(Eng: TDrawEngine; const R: TDERect);
var
  amber, teal, faint, ink, dim, red: TDEColor;
  i, n: Integer;
  rec: TPB_Frame_Rec;
  bx0, bw, px, x, base, hgt: Single;
begin
  amber := DEColor(1.0, 0.72, 0.30, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  red := DEColor(1.0, 0.42, 0.40, 1);

  Draw_Card(Eng, R, 'TIMELINE', teal);
  if FLab = nil then
      Exit;

  Eng.DrawText('bar height is picture type; amber is a keyframe', 9,
    RectV2(R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - 260, R[0, 1] + 44), faint, False);
  Eng.DrawText('I', 10, RectV2(R[1, 0] - 120, R[0, 1] + 30, R[1, 0] - 106, R[0, 1] + 44), amber, False);
  Eng.DrawText('P', 10, RectV2(R[1, 0] - 92, R[0, 1] + 30, R[1, 0] - 78, R[0, 1] + 44), dim, False);
  Eng.DrawText('B', 10, RectV2(R[1, 0] - 64, R[0, 1] + 30, R[1, 0] - 50, R[0, 1] + 44), faint, False);

  n := FLab.Frame_Count;
  bx0 := R[0, 0] + 18;
  bw := R[1, 0] - R[0, 0] - 36;
  { 108 keeps the axis labels inside the card: at 116 the last text row landed at y 704, four pixels below the card's bottom edge. }
  base := R[0, 1] + 108;
  FTimeRect := RectV2(bx0, base - 52, bx0 + bw, base + 6);

  Eng.FillBox(RectV2(bx0, base - 52, bx0 + bw, base), DEColor(0.055, 0.066, 0.088, 1));
  if n > 0 then
    begin
      px := bw / n;
      for i := 0 to n - 1 do
        begin
          rec := FLab.Frame_Rec(i);
          if rec.Key then
            begin
              hgt := 42;
              Eng.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4, base), amber);
            end
          else
            begin
              if rec.Pic = 3 then
                begin
                  hgt := 12;
                  Eng.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4, base),
                    DEColor(0.26, 0.32, 0.42, 1));
                end
              else
                begin
                  hgt := 22;
                  Eng.FillBox(RectV2(bx0 + i * px, base - hgt, bx0 + (i + 1) * px - 0.4, base),
                    DEColor(0.42, 0.62, 0.62, 1));
                end;
            end;
        end;
      { The selection is a column, not a tick, so it stays visible on top of a
        keyframe bar it happens to sit on. }
      x := bx0 + (FSel + 0.5) * px;
      Eng.DrawLine(Vec2(x, base - 50), Vec2(x, base + 2), ink, 2);
      Eng.FillBox(RectV2(x - 3, base - 53, x + 3, base - 47), ink);
    end;
  Eng.DrawLine(Vec2(bx0, base), Vec2(bx0 + bw, base), DEColor(0.24, 0.30, 0.40, 1), 1);

  Eng.DrawText('0.000 s', 9, RectV2(bx0, base + 4, bx0 + 120, base + 16), faint, False);
  Eng.DrawText(FormatFloat('0.000', FLab.Duration) + ' s', 9,
    RectV2(bx0 + bw - 120, base + 4, bx0 + bw, base + 16), faint, False);
  Eng.DrawText(Format('selected f %d at %s s', [FSel,
    FormatFloat('0.000', FLab.Frame_Rec(FSel).Time)]), 10,
    RectV2(bx0 + 140, base + 4, bx0 + bw - 130, base + 16), ink, False);
end;

procedure TSeekIndexForm.Draw_Log_Card(Eng: TDrawEngine; const R: TDERect);
var
  dim, faint: TDEColor;
  i, n0, j: Integer;
  s: string;
begin
  dim := DEColor(0.60, 0.68, 0.78, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);

  Draw_Card(Eng, R, 'RUN LOG', DEColor(0.40, 0.55, 0.75, 1));
  if FLog = nil then
      Exit;
  Eng.DrawText('the same lines <exe>_run.log carries', 9,
    RectV2(R[0, 0] + 16, R[0, 1] + 30, R[1, 0] - 12, R[0, 1] + 44), faint, False);

  n0 := Max(0, FLog.Count - PB_LOG_SHOWN);
  j := 0;
  for i := n0 to FLog.Count - 1 do
    begin
      s := FLog[i];
      if Length(s) > 118 then
          s := Copy(s, 1, 118);
      Eng.DrawText(s, 10,
        RectV2(R[0, 0] + 16, R[0, 1] + 48 + j * 14, R[1, 0] - 12, R[0, 1] + 62 + j * 14),
        dim, False);
      Inc(j);
    end;
end;

procedure TSeekIndexForm.Draw_Cert_Card(Eng: TDrawEngine; const R: TDERect);
var
  ink, dim, faint, green, red, teal, verdict_c, row_c: TDEColor;
  i, si, n: Integer;
  srec: TPB_Seek_Rec;
  y: Single;
  ok: Boolean;
  line: string;
begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  green := DEColor(0.45, 0.88, 0.55, 1);
  red := DEColor(1.0, 0.42, 0.40, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);

  Draw_Card(Eng, R, 'CERTIFICATION', green);
  if FLab = nil then
      Exit;

  ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
  if ok then
      verdict_c := green
  else
      verdict_c := red;
  Eng.DrawText(Format('%d / %d', [FLab.Matched, FLab.Certified]), 46,
    RectV2(R[0, 0] + 16, R[0, 1] + 38, R[1, 0] - 16, R[0, 1] + 96),
    verdict_c, False);
  Eng.DrawText('seek requests that returned their own frame', 9,
    RectV2(R[0, 0] + 16, R[0, 1] + 94, R[1, 0] - 16, R[0, 1] + 108), faint, False);

  y := R[0, 1] + 118;
  Eng.DrawText('MISMATCH', 9, RectV2(R[0, 0] + 16, y, R[0, 0] + 190, y + 12), faint, False);
  Eng.DrawText(Format('%d', [FLab.Certified - FLab.Matched]), 15,
    RectV2(R[0, 0] + 16, y + 11, R[0, 0] + 190, y + 34),
    verdict_c, False);
  Eng.DrawText('MAX LUMA DELTA', 9, RectV2(R[0, 0] + 200, y, R[1, 0] - 16, y + 12), faint, False);
  Eng.DrawText(PB_K(FLab.Max_Delta), 15,
    RectV2(R[0, 0] + 200, y + 11, R[1, 0] - 16, y + 34), ink, False);

  y := y + 40;
  Eng.DrawText('AVG SEEK', 9, RectV2(R[0, 0] + 16, y, R[0, 0] + 190, y + 12), faint, False);
  Eng.DrawText(FormatFloat('0.0', FLab.Avg_Ms) + ' ms', 15,
    RectV2(R[0, 0] + 16, y + 11, R[0, 0] + 190, y + 34), teal, False);
  Eng.DrawText('MIN / MAX', 9, RectV2(R[0, 0] + 200, y, R[1, 0] - 16, y + 12), faint, False);
  Eng.DrawText(Format('%s / %s ms', [FormatFloat('0.0', FLab.Min_Ms),
    FormatFloat('0.0', FLab.Max_Ms)]), 13,
    RectV2(R[0, 0] + 200, y + 11, R[1, 0] - 16, y + 34), dim, False);

  y := y + 46;
  Eng.DrawLine(Vec2(R[0, 0] + 16, y), Vec2(R[1, 0] - 16, y), DEColor(0.16, 0.20, 0.27, 1), 1);
  y := y + 8;
  Eng.DrawText('FRAME    WANT            GOT             MS     RESULT', 9,
    RectV2(R[0, 0] + 16, y, R[1, 0] - 16, y + 12), faint, False);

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
          row_c := dim
      else
          row_c := red;
      y := y + 18;
      line := Format('f %-5d %-15s %-15s %5.1f  %s',
        [srec.Target, PB_K(srec.Want), PB_K(srec.Got), srec.Ms,
        IfThen(srec.Match, 'landed', 'OFF')]);
      Eng.DrawText(line, 10,
        RectV2(R[0, 0] + 16, y, R[1, 0] - 16, y + 14),
        row_c, False);
    end;
  if FLab.Certified > si + n then
      Eng.DrawText(Format('+ %d more tested', [FLab.Certified - si - n]), 9,
        RectV2(R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - 16, R[1, 1] - 8), faint, False)
  else if FLab.Certified = 0 then
      Eng.DrawText('the certifying pass did not run', 10,
        RectV2(R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - 16, R[1, 1] - 8), red, False);
end;

procedure TSeekIndexForm.Draw_Gop_Card(Eng: TDrawEngine; const R: TDERect);
var
  ink, dim, faint, teal, amber: TDEColor;
  y: Single;

  procedure Row(const ALabel, AValue: string; AC: TDEColor);
  begin
    Eng.DrawText(ALabel, 9, RectV2(R[0, 0] + 16, y, R[0, 0] + 200, y + 12), faint, False);
    Eng.DrawText(AValue, 13, RectV2(R[0, 0] + 16, y + 10, R[1, 0] - 16, y + 32), AC, False);
    y := y + 38;
  end;

begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.56, 0.64, 0.75, 1);
  faint := DEColor(0.38, 0.45, 0.55, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);

  Draw_Card(Eng, R, 'GOP SHAPE', amber);
  if FLab = nil then
      Exit;
  y := R[0, 1] + 42;

  Row('KEYFRAMES', Format('%d of %d frames', [FLab.Key_Count, FLab.Frame_Count]), amber);
  Row('GOP  MIN / AVG / MAX', Format('%d  /  %.1f  /  %d',
    [FLab.GOP_Min, FLab.GOP_Avg, FLab.GOP_Max]), ink);
  Row('DECLARED / SCANNED', Format('%d  /  %d', [FLab.Declared_Frames, FLab.Frame_Count]), dim);
  Row('DURATION  /  FPS', Format('%s s  /  %.2f',
    [FormatFloat('0.000', FLab.Duration), FLab.FPS]), dim);
  Row('CODEC  /  FRAME SIZE', Format('%s  /  %dx%d',
    [FLab.Codec_Name, FLab.Frame_W, FLab.Frame_H]), dim);
  Row('THUMBNAILS', Format('%s at %dx%d',
    [IfThen(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count) + ' kept', 'not kept'),
    THUMB_W, THUMB_H]), teal);
  Eng.DrawText('arrows / wheel step one frame, N and P step one keyframe', 9,
    RectV2(R[0, 0] + 16, R[1, 1] - 24, R[1, 0] - 16, R[1, 1] - 8), faint, False);
end;

{ The guide, on F1. Two columns of prose rather than a manual: this page is
  read once, by someone who has just double clicked an exe and is looking at a
  wall of numbers. Everything it explains is a thing the page itself shows. }
procedure TSeekIndexForm.Draw_Help(Eng: TDrawEngine; const AW, AH: Integer);
var
  ink, dim, faint, teal, amber: TDEColor;
  yL, yR, xL, xR, wL, wR: Single;
  R: TDERect;

  procedure Ln(const S: string; ASize: Integer; AC: TDEColor; AGap: Single);
  begin
    Eng.DrawText(S, ASize, RectV2(xL, yL, xL + wL, yL + ASize + 8), AC, False);
    yL := yL + AGap;
  end;

  procedure LnR(const S: string; ASize: Integer; AC: TDEColor; AGap: Single);
  begin
    Eng.DrawText(S, ASize, RectV2(xR, yR, xR + wR, yR + ASize + 8), AC, False);
    yR := yR + AGap;
  end;

begin
  ink := DEColor(0.95, 0.97, 1.0, 1);
  dim := DEColor(0.62, 0.70, 0.81, 1);
  faint := DEColor(0.44, 0.52, 0.62, 1);
  teal := DEColor(0.35, 0.85, 0.80, 1);
  amber := DEColor(1.0, 0.72, 0.30, 1);

  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.020, 0.026, 0.038, 1));
  { Ends where the prose ends: the two columns close at y 633, and a panel
    running to 860 left 220 px of nothing under them. }
  R := RectV2(60, 44, AW - 60, 700);
  Eng.FillBox(R, DEColor(0.062, 0.076, 0.102, 1));
  Eng.DrawBox(R, DEColor(0.35, 0.85, 0.80, 1), 2);

  Eng.DrawText('HOW TO READ THIS PAGE', 22,
    RectV2(R[0, 0] + 38, R[0, 1] + 26, R[1, 0] - 300, R[0, 1] + 60), ink, False);
  Eng.DrawText('F1 or ESC closes this', 12,
    RectV2(R[1, 0] - 300, R[0, 1] + 32, R[1, 0] - 38, R[0, 1] + 54), teal, False);
  Eng.DrawLine(Vec2(R[0, 0] + 38, R[0, 1] + 76), Vec2(R[1, 0] - 38, R[0, 1] + 76),
    DEColor(0.16, 0.20, 0.27, 1), 1);

  xL := R[0, 0] + 38;
  wL := 660;
  xR := R[0, 0] + 760;
  wR := 660;
  yL := R[0, 1] + 92;
  yR := yL;

  Ln('WHAT THIS IS', 13, teal, 26);
  Ln('Every seek on this page is one question: when the player is asked', 11, ink, 17);
  Ln('for frame 47, does it hand back frame 47 - or does it hand back', 11, ink, 17);
  Ln('frame 30, the last keyframe, and hope nobody looks?', 11, ink, 17);
  yL := yL + 6;
  Ln('A seek that returns the wrong picture does not look broken. It shows', 11, dim, 17);
  Ln('up months later, as a one frame flash in a render or a wrong frame', 11, dim, 17);
  Ln('in a subtitle pass. So the clip is decoded once, in order, and the', 11, dim, 17);
  Ln('luma sum of every frame is kept as truth. Then every frame is asked', 11, dim, 17);
  Ln('for by its own timestamp and compared with that truth.', 11, dim, 17);
  yL := yL + 12;

  Ln('HOW TO DRIVE IT', 13, teal, 26);
  Ln('click a tile, or the timeline          select that frame', 11, ink, 18);
  Ln('LEFT / RIGHT, or the wheel             one frame', 11, ink, 18);
  Ln('N / P                                  one keyframe', 11, ink, 18);
  Ln('HOME / END                             first / last frame', 11, ink, 18);
  Ln('O                                      open another clip', 11, ink, 18);
  Ln('R                                      rescan this clip', 11, ink, 18);
  Ln('S                       write <exe>_screen.png beside the log', 11, ink, 18);
  Ln('F1 / ESC                               this panel', 11, ink, 18);
  yL := yL + 12;

  Ln('READING THE VERDICT', 13, teal, 26);
  Ln('"300 / 300" with MAX LUMA DELTA 0 means every seek came back with', 11, dim, 17);
  Ln('the frame it asked for. A non zero delta means a wrong picture even', 11, dim, 17);
  Ln('when the count looks green: the delta is summed over the luma plane,', 11, dim, 17);
  Ln('so one frame of slip moves it by tens of thousands.', 11, dim, 17);

  LnR('THE SEVEN PANELS', 13, teal, 26);
  LnR('KEYFRAME INDEX   the frames a seek may land on, and the distance', 10, dim, 16);
  LnR('                 to the next one', 10, dim, 16);
  LnR('SELECTED FRAME   the frame you picked: its type, its luma, and its', 10, dim, 16);
  LnR('                 own seek verdict', 10, dim, 16);
  LnR('CONTACT SHEET    the keyframes as pictures - click one', 10, dim, 16);
  LnR('TIMELINE         one bar per frame: amber keyframe, tall P, short B;', 10, dim, 16);
  LnR('                 the white column is the selection', 10, dim, 16);
  LnR('RUN LOG          the lines <exe>_run.log carries', 10, dim, 16);
  LnR('CERTIFICATION    how many seeks landed, and the last eight in a table', 10, dim, 16);
  LnR('GOP SHAPE        keyframe spacing, declared vs scanned frames, codec', 10, dim, 16);
  yR := yR + 12;

  LnR('WHY THIS IS THE HARD PART', 13, teal, 26);
  LnR('Only the first frame of a GOP is stored whole; every frame after it', 11, dim, 17);
  LnR('is a difference. Ask for one of those and the reader must go back to', 11, dim, 17);
  LnR('the keyframe and decode forward, dropping the frames in between. Drop', 11, dim, 17);
  LnR('one too many or one too few and the picture is merely plausible - so', 11, dim, 17);
  LnR('this had to be measured, not eyeballed.', 11, dim, 17);
  yR := yR + 12;

  LnR('THE CLIPS THIS SHIPS WITH', 13, teal, 26);
  LnR('gop30_nob.mp4   300 frames, 10 keyframes, no B frames (I P P P P)', 10, dim, 16);
  LnR('gop30_b3.mp4    300 frames, 10 keyframes, 3 B frames (I B P P B)', 10, dim, 16);
  LnR('640x360 @ 25 fps, GOP 30, keyint_min 30, scene cut off, crf 20', 10, faint, 16);
  yR := yR + 12;

  LnR('COMMAND LINE', 13, teal, 26);
  LnR('_903_SeekIndexLab.exe [work dir] [--media=clip] [--step=N] [--sel=N] [--ui]', 10, dim, 16);
  LnR('no arguments  ->  this window', 10, dim, 16);
  LnR('any argument  ->  unattended: <exe>_screen.png + <exe>_run.log are written and', 10, dim, 16);
  LnR('                 the exit code is the number of failed checks', 10, dim, 16);
end;

end.






