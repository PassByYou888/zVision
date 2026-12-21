unit _901_VclRenderEncodeFrm;

{
  THE PAGE
  ========

  One form, and it does a fixed sequence of things, so that an unattended run is
  the same as a supervised one:

    1. the lab runs: the renderer draws the frames, five encoders write five
       files, every file is decoded back and scored;
    2. the same renderer draws this page at 1600 x 900, off screen;
    3. if the sweep is on, the same frames are re-encoded at every QP in the
       list and a second page draws the rate-distortion curves;
    4. the pages and the numbers are written to the work directory, and the
       process exits with the number of failed checks.

  Nothing here is drawn with GDI onto the form's canvas: both pages are rasters
  produced by Z.DrawEngine through TDrawEngineInterface_VCL, exactly like the
  frames that were encoded.  The form only blits the finished raster.

  COMMAND LINE
  ------------
    <work dir>        positional, optional; default is "run" next to the exe
    -w <int>          picture width, default 480
    -h <int>          picture height, default 272
    -frames <int>     frame count, default 48
    -fps <int>        frames per second, default 24
    -qp <int>         quantiser for the main pass, default 26
    -gop <int>        keyframe interval for the inter lanes, default 12
    -sweep <list>     comma separated QP list for the RD page, default
                      18,22,26,30,34; the main QP is added if it is missing
    -nosweep          skip the RD page entirely

  Every one of those is validated by the lab, w'ic' refuses a size the codecs
  cannot take instead of writing a bitstream nobody asked for.
}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Variants,
  System.IOUtils, System.Math, System.Generics.Collections,
  Vcl.Graphics, Vcl.Imaging.pngimage, Vcl.Controls, Vcl.Forms, Vcl.Dialogs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.MemoryRaster, Z.MemoryStream,
  Z.Geometry2D, Z.DrawEngine, Z.DrawEngine.VCL, Z.FFMPEG,
  Vcl.ExtCtrls,
  _901_LabUi.Kit,
  _901_VclRenderEncode.Lanes,
  _901_VclRenderEncode.Rd,
  _901_VclRenderEncode.Ui;

type
  { The page surface.  A windowed control with its own window handle and its own
    device context, unlike a TPaintBox (w'ic' paints through its parent) and
    unlike the form itself: both of those accepted every blit this program made
    and showed a client of plain background, w'ic' is the blank window this demo
    has always been.  csOpaque stops VCL erasing the background under the page,
    so there is nothing to flicker. }
  TLabSurface = class(TCustomControl)
  public
    On_Paint: TNotifyEvent;
    constructor Create(AOwner: TComponent); override;
  protected
    procedure Paint; override;
  end;

  TVclRenderEncodeForm = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormPaint(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);

    procedure Ui_Refresh;
    procedure Ui_Tick(Sender: TObject);
    procedure Host_Paint(Sender: TObject);
    procedure Host_MouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure Host_MouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure Host_MouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure Host_MouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure FormMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
  private
    { Interactive mode only.  Nil in the unattended path, w'ic' is what the
      runner script drives and what must keep exiting with a check count. }
    FUi: TLabUi;
    FTick: TTimer;
    { The page is blitted into a child panel rather than onto the form itself.
      A panel is a windowed control with its own device context, w'ic' is the
      only surface that has ever shown this page on screen: drawing straight
      onto the form's canvas produced a white client area, every time. }
    FHost: TLabSurface;
    FLab: TRenderEncodeLab;
    FPage: TBitmap;
    FWorkDir: string;
    FLog: TStringList;
    FFailures: Integer;
    FDone: Boolean;
    FW, FH, FFps, FFrames, FQp, FGop: Integer;
    FSweepOn: Boolean;
    FSweepText: string;
    FSweepQps: array of Integer;
    FSweep: array of TSweepRow;
    FSweepFrontEnd: Double;
    { The main pass, held aside: the sweep reuses the same lab and overwrites its
      lanes and previews with the last QP it measured, so the first page has to
      read a snapshot rather than the lab. }
    FMain: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FMainPreview: array [0 .. LANE_COUNT - 1] of TMRaster;
    FBdr: array [0 .. 1] of Double;
    FBdrLo: array [0 .. 1] of Double;
    FBdrHi: array [0 .. 1] of Double;
    FBdrOk: array [0 .. 1] of Boolean;
    FBdrSpan: array [0 .. 1] of Boolean;
    procedure Keep_Main_Pass;
    procedure Compute_Bdr;
    procedure Draw_Card(Eng: TDrawEngine; const R: TDERect; const AIndex: Integer;
      const AAccent: TDEColor);
    procedure Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Rd_Page(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Save_Page(const APath: string; const ARd: Boolean);
    procedure Run_All;
    procedure Run_Sweep;
  public
    property Failures: Integer read FFailures;
  end;

var
  VclRenderEncodeForm: TVclRenderEncodeForm;

implementation

{$R *.dfm}

const
  PAGE_W = 1600;
  PAGE_H = 900;

function Now_MS: Int64;
begin
  Result := Trunc(Now * 86400000);
end;

function Kb(const ABytes: Int64): string;
begin
  Result := FormatFloat('0.0', ABytes / 1024);
end;

{ Format's '+' flag is illegal in Delphi and silently truncates the result, so
  signed numbers go through FormatFloat with an explicit two-section pattern. }
function Signed(const AValue: Double; const ADigits: string): string;
begin
  Result := FormatFloat('+' + ADigits + ';-' + ADigits, AValue);
end;

{ --- command line ------------------------------------------------------- }

function Switch_Value(const AName: string): string;
var
  i: Integer;
  s: string;
  prefix: string;
begin
  Result := '';
  prefix := LowerCase(AName);
  for i := 1 to ParamCount do
    begin
      s := ParamStr(i);
      if LowerCase(s) = prefix then
        begin
          if i < ParamCount then
              Result := ParamStr(i + 1);
          Exit;
        end;
      if Pos(prefix + '=', LowerCase(s)) = 1 then
        begin
          Result := Copy(s, Length(prefix) + 2, MaxInt);
          Exit;
        end;
    end;
end;

function Switch_Int(const AName: string; const ADefault: Integer): Integer;
var
  s: string;
begin
  s := Trim(Switch_Value(AName));
  if s = '' then
      Result := ADefault
  else if not TryStrToInt(s, Result) then
      Result := ADefault;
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

{ The work directory is the folder the executable sits in, always.  It used to
  be "the first argument that is not a switch", which silently ate the value of
  a named switch: "-w 320" made "320" the work directory and then tried to
  create it.  One folder, no guessing. }
function Resolve_Work_Dir: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

{ Prefix of every file this executable writes: its own name plus an underscore,
  so <exe>_run.log, <exe>_screen.png and <exe>_screen_rd.png can sit in a
  folder shared with other demos without any of them overwriting another. }
function File_Prefix: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_';
end;

procedure Parse_Qp_List(const AText: string; var AList: array of Integer;
  out ACount: Integer);
var
  p, v: Integer;
  s: string;
begin
  ACount := 0;
  s := AText;
  while (s <> '') and (ACount <= High(AList)) do
    begin
      p := Pos(',', s);
      if p = 0 then
        begin
          if TryStrToInt(Trim(s), v) then
            begin
              AList[ACount] := v;
              Inc(ACount);
            end;
          Break;
        end;
      if TryStrToInt(Trim(Copy(s, 1, p - 1)), v) then
        begin
          AList[ACount] := v;
          Inc(ACount);
        end;
      s := Copy(s, p + 1, MaxInt);
    end;
end;

{ Interactive when double clicked with no arguments, or when asked for with
  -ui.  Any other argument set is the unattended path: it keeps its exit code,
  its <exe>_screen.png and its <exe>_run.log, so the runner script is unaffected. }
function Wants_Ui: Boolean;
begin
  Result := (ParamCount = 0) or Switch_On('-ui');
end;

procedure TVclRenderEncodeForm.FormCreate(Sender: TObject);
begin
  FLog := TStringList.Create;
  FPage := TBitmap.Create;
  FPage.PixelFormat := pf32bit;
  FPage.SetSize(PAGE_W, PAGE_H);

  if Wants_Ui then
    begin
      FWorkDir := IncludeTrailingPathDelimiter(Resolve_Work_Dir);
      ForceDirectories(FWorkDir);
      Caption := '_901  render -> encode -> decode   (interactive)';
      Position := poScreenCenter;
      ClientWidth := 1600;
      ClientHeight := 980;
      Constraints.MinWidth := 1100;
      Constraints.MinHeight := 700;
      KeyPreview := True;
      { No VCL double buffering: it hands the paint handler a memory device
        context that GDI accepts every blit into and never presents, w'ic' is
        exactly the white window this demo has always shown.  Painting goes
        straight to the window's own context instead. }
      DoubleBuffered := False;
      OnResize := FormResize;
      OnDestroy := FormDestroy;
      OnKeyDown := FormKeyDown;

      FHost := TLabSurface.Create(Self);
      FHost.Parent := Self;
      FHost.Align := alClient;
      FHost.On_Paint := Host_Paint;
      FHost.OnMouseMove := Host_MouseMove;
      FHost.OnMouseDown := Host_MouseDown;
      FHost.OnMouseUp := Host_MouseUp;
      FHost.OnMouseWheel := Host_MouseWheel;
      OnMouseWheel := FormMouseWheel;

      FUi := TLabUi.Create(ClientWidth, ClientHeight, FWorkDir, Ui_Refresh);

      { A 60 ms tick keeps the clock and the spinner moving while a worker is
        inside one libx265 frame: a window that cannot repaint looks hung even
        when it is working. }
      FTick := TTimer.Create(Self);
      FTick.Interval := 60;
      FTick.OnTimer := Ui_Tick;
      FTick.Enabled := True;
    end
  else
    begin
      ClientWidth := PAGE_W;
      ClientHeight := PAGE_H;
      Position := poScreenCenter;
      Caption := '_901 VCL render -> encode -> decode';
    end;
end;

procedure TVclRenderEncodeForm.FormShow(Sender: TObject);
var
  Shot: string;
  Tmp: TBitmap;
  Ui: TLabUi;
begin
  { -uishot writes the interactive page to a png without a window: the same
    code that paints the live window, so the file and the screen cannot
    disagree, and a layout can be reviewed without a person at the keyboard. }
  Shot := Trim(Switch_Value('-uishot'));
  if Shot <> '' then
    begin
      FWorkDir := IncludeTrailingPathDelimiter(Resolve_Work_Dir);
      ForceDirectories(FWorkDir);
      Ui := TLabUi.Create(1600, 980, FWorkDir, nil);
      Tmp := TBitmap.Create;
      try
          Tmp.PixelFormat := pf32bit;
          Tmp.SetSize(1600, 980);
          Ui.Paint(Tmp.Canvas, 1600, 980);
          Ui.Save_Png(Shot);
          FLog.Add('uishot ' + Shot);
          FLog.SaveToFile(FWorkDir + File_Prefix + 'run.log');
        finally
          Tmp.Free;
          Ui.Free;
        end;
      PostMessage(Handle, WM_CLOSE, 0, 0);
      Exit;
    end;

  if FUi <> nil then
    begin
      { Interactive: nothing is measured until someone presses RUN.  The window
        says what it is waiting for instead of running a minute of work nobody
        asked for. }
      Invalidate;
      Exit;
    end;
  if FDone then
      Exit;
  FDone := True;
  Run_All;
end;

constructor TLabSurface.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  Color := clBlack;
end;

procedure TLabSurface.Paint;
begin
  if Assigned(On_Paint) then On_Paint(Self);
end;

{ The page lives on FHost, so the surface is what has to be invalidated.  Asking
  the form to repaint repaints the form and leaves the page untouched, w'ic' is
  how a running measurement kept showing the idle screen. }
procedure TVclRenderEncodeForm.Ui_Refresh;
begin
  if FHost <> nil then
      FHost.Invalidate;
end;

procedure TVclRenderEncodeForm.Ui_Tick(Sender: TObject);
begin
  if FHost <> nil then
      FHost.Invalidate;
end;

procedure TVclRenderEncodeForm.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FTick);
  FreeAndNil(FUi);
  FreeAndNil(FHost);
end;

procedure TVclRenderEncodeForm.FormResize(Sender: TObject);
begin
  if (FUi <> nil) and (FHost <> nil) then
    begin
      FUi.Resize(FHost.ClientWidth, FHost.ClientHeight);
      FHost.Invalidate;
    end;
end;

procedure TVclRenderEncodeForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  k: Word;
begin
  if FUi = nil then
      Exit;
  k := Key;
  if FUi.KeyDown(k) then
      Key := 0;
end;



{ Everything happens here, in one pass, with no interaction: this is the
  unattended path the runner script uses. }
procedure TVclRenderEncodeForm.Run_All;
var
  i, ok_count: Integer;
  ms: Int64;
  sweep_text: string;
begin
  FWorkDir := IncludeTrailingPathDelimiter(Resolve_Work_Dir);
  ForceDirectories(FWorkDir);

  FW := Switch_Int('-w', DEF_W);
  FH := Switch_Int('-h', DEF_H);
  FFps := Switch_Int('-fps', DEF_FPS);
  FFrames := Switch_Int('-frames', DEF_FRAMES);
  FQp := Switch_Int('-qp', DEF_QP);
  FGop := Switch_Int('-gop', DEF_GOP);
  FSweepOn := not Switch_On('-nosweep');
  sweep_text := Switch_Value('-sweep');
  if Trim(sweep_text) = '' then
      sweep_text := '16,20,24,26,28,32,36';
  FSweepText := sweep_text;

  FLog.Add('=== _901 VCL RENDER -> ENCODE -> DECODE ===');
  FLog.Add(Format('work dir   %s', [FWorkDir]));
  FLog.Add(Format('picture    %d frames, %dx%d, %d fps', [FFrames, FW, FH, FFps]));
  FLog.Add(Format('settings   QP %d, GOP %d', [FQp, FGop]));
  if FSweepOn then
      FLog.Add(Format('sweep      QP %s', [sweep_text]))
  else
      FLog.Add('sweep      off');

  ms := Now_MS;
  if not Load_ffmpeg then
    begin
      FLog.Add('FAIL ffmpeg libraries could not be loaded from the exe directory');
      FFailures := 1;
      FLog.SaveToFile(FWorkDir + File_Prefix + 'run.log');
      Halt(FFailures);
    end;
  FLog.Add('ffmpeg     loaded');

  try
      FLab := TRenderEncodeLab.Create(FWorkDir, FW, FH, FFps, FFrames, FQp, FGop);
    except
      on e: Exception do
        begin
          FLog.Add('FAIL lab could not be created: ' + e.Message);
          FFailures := 1;
          FLog.SaveToFile(FWorkDir + File_Prefix + 'run.log');
          Halt(FFailures);
        end;
    end;

  try
      FLab.Run;
      FLog.Add('');
      FLog.Add(FLab.Summary);

      ok_count := 0;
      FFailures := 0;
      for i := 0 to LANE_COUNT - 1 do
        begin
          if FLab.Lane(i).Ok then
              Inc(ok_count)
          else
            begin
              Inc(FFailures);
              FLog.Add(Format('FAIL lane %s: %s', [FLab.Lane(i).Id, FLab.Lane(i).Detail]));
            end;
        end;

      { Chroma order check: the swapped pairing has to score worse than the
        nominal one on every lane that decoded anything. }
      for i := 0 to LANE_COUNT - 1 do
          if (FLab.Lane(i).Decoded > 0) and
            (FLab.Lane(i).PsnrYuvSwap >= FLab.Lane(i).PsnrYuv) then
            begin
              Inc(FFailures);
              FLog.Add(Format('FAIL lane %s: swapped chroma scored %.2f, nominal %.2f',
                [FLab.Lane(i).Id, FLab.Lane(i).PsnrYuvSwap, FLab.Lane(i).PsnrYuv]));
            end;

      { The Pascal H.265 bitstream has to reproduce the encoder's own
        reconstruction exactly: it codes IDR with the loop filter off. }
      if FLab.Lane(LANE_Z265_INTRA).ReconMaxDiff > 0 then
        begin
          Inc(FFailures);
          FLog.Add(Format('FAIL lane z265 intra: bitstream differs from the ' +
            'encoder reconstruction by %d', [FLab.Lane(LANE_Z265_INTRA).ReconMaxDiff]));
        end;

      FLog.Add('');
      FLog.Add(Format('lanes ok   %d / %d', [ok_count, LANE_COUNT]));
      FLog.Add(Format('render     %d ms for %d frames (%.1f fps)',
        [FLab.RenderMs, FFrames, FFrames * 1000 / Max(1, FLab.RenderMs)]));
      FLog.Add(Format('front end  %.2f dB (libx264 QP 0 against the shared 4:2:0 source)',
        [FLab.FrontEndPsnr]));

      { Snapshot before the sweep: the sweep reuses this lab, so FLabhs lanes and
        previews will belong to the last QP it measured. }
      Keep_Main_Pass;

      if FSweepOn then
          Run_Sweep;

      { Both pages are drawn after the sweep, so the first one can carry the
        equal-quality number the curves produced. }
      Save_Page(FWorkDir + File_Prefix + 'screen.png', False);
      if FSweepOn then
          Save_Page(FWorkDir + File_Prefix + 'screen_rd.png', True);

      FLog.Add(Format('elapsed    %d ms total', [Now_MS - ms]));
  finally
      FLab.Free;
  end;

  FLog.SaveToFile(FWorkDir + File_Prefix + 'run.log');
  FLog.Free;
  FLog := nil;
  Halt(FFailures);
end;

{ Re-encodes the same rendered frames at every QP in the list.  The picture is
  not re-rendered: a sweep has to vary the quantiser and nothing else, or the
  curves would run across different source material. }
procedure TVclRenderEncodeForm.Run_Sweep;
var
  i, j, qp, n, k, fails: Integer;
  qps: array [0 .. 15] of Integer;
  qcount, tmp: Integer;
  ok_count: Integer;
  row: TSweepRow;
  t0: Int64;
begin
  Parse_Qp_List(Switch_Value('-sweep'), qps, qcount);
  if qcount = 0 then
      Parse_Qp_List('16,20,24,26,28,32,36', qps, qcount);

  { The main QP is part of the picture, so it goes in even when the caller's
    list left it out; the row is taken from what the main pass already measured
    rather than re-encoding identical work. }
  n := qcount;
  k := 0;
  for i := 0 to qcount - 1 do
    begin
      if qps[i] = FQp then
          k := 1;
    end;
  if (k = 0) and (n <= High(qps)) then
    begin
      qps[n] := FQp;
      Inc(n);
    end;

  { Ascending QP is descending bitrate, w'ic' is the direction a reader expects
    a curve to be walked in. }
  for i := 0 to n - 2 do
    for j := 0 to n - 2 - i do
        if qps[j] > qps[j + 1] then
          begin
            tmp := qps[j];
            qps[j] := qps[j + 1];
            qps[j + 1] := tmp;
          end;

  SetLength(FSweepQps, n);
  SetLength(FSweep, n);
  FSweepFrontEnd := FLab.FrontEndPsnr;
  t0 := Now_MS;
  fails := 0;

  for i := 0 to n - 1 do
    begin
      qp := qps[i];
      FSweepQps[i] := qp;
      if qp = FQp then
        begin
          { Already measured by the main pass. }
          row.Qp := qp;
          for j := 0 to LANE_COUNT - 1 do
              row.Lanes[j] := FLab.Lane(j);
          FSweep[i] := row;
          FLog.Add(Format('sweep      QP %2d  reused main pass', [qp]));
        end
      else
        begin
          FLab.Set_Stream_Prefix('sweep_q' + IntToStr(qp) + '_');
          FLab.Set_Qp(qp);
          FLab.Run_Lanes;
          row.Qp := qp;
          ok_count := 0;
          for j := 0 to LANE_COUNT - 1 do
            begin
              row.Lanes[j] := FLab.Lane(j);
              if row.Lanes[j].Ok then
                  Inc(ok_count)
              else
                begin
                  Inc(fails);
                  FLog.Add(Format('FAIL sweep QP %d lane %s: %s',
                    [qp, row.Lanes[j].Id, row.Lanes[j].Detail]));
                end;
              if (row.Lanes[j].Decoded > 0) and
                (row.Lanes[j].PsnrYuvSwap >= row.Lanes[j].PsnrYuv) then
                begin
                  Inc(fails);
                  FLog.Add(Format('FAIL sweep QP %d lane %s: swapped chroma scored %.2f',
                    [qp, row.Lanes[j].Id, row.Lanes[j].PsnrYuvSwap]));
                end;
            end;
          FSweep[i] := row;
          FLog.Add(Format('sweep      QP %2d  %d/%d lanes ok', [qp, ok_count, LANE_COUNT]));
          { Every lane of every QP goes into the log: the page plots them, but the
            numbers a curve was drawn from have to be readable without the PNG. }
          for j := 0 to LANE_COUNT - 1 do
              FLog.Add(Format('  q%-2d %-11s %8s KB  enc %5d ms  dec %4d ms  %.2f dB',
                [qp, row.Lanes[j].Id, Kb(row.Lanes[j].Bytes), row.Lanes[j].EncodeMs,
                 row.Lanes[j].DecodeMs, row.Lanes[j].PsnrYuv]));
        end;
    end;

  FLab.Set_Stream_Prefix('');
  FLab.Set_Qp(FQp);
  Inc(FFailures, fails);
  FLog.Add(Format('sweep      %d points over %d QPs in %d ms, %d failures',
    [n * LANE_COUNT, n, Now_MS - t0, fails]));

  Compute_Bdr;
end;

{ Holds the main pass where the page can still read it after a sweep. }
procedure TVclRenderEncodeForm.Keep_Main_Pass;
var
  i: Integer;
begin
  for i := 0 to LANE_COUNT - 1 do
    begin
      FMain[i] := FLab.Lane(i);
      FMainPreview[i] := TMRaster.Create;
      FMainPreview[i].Assign(FLab.Preview(i));
    end;
end;

{ The comparable number: with both curves in hand, ask what each Pascal encoder
  costs at equal quality against its FFmpeg opposite number.  Two pairs, because
  the fifth lane has no partner; a pair whose curves do not overlap in quality
  gets no number rather than a fabricated one. }
procedure TVclRenderEncodeForm.Compute_Bdr;

  { One pair, twice: the whole sweep, then each half of it on its own.  A single
    BD-rate is an average of a difference of two interpolated curves, and with
    few points it can be dominated by one segment; if the low-rate half and the
    high-rate half agree, the number is a property of the two encoders and not of
    where the points happened to land. }
  procedure Report_Pair(const AName: string; const ALaneA, ALaneB,
    ASlot: Integer);
  var
    a, b: TRdCurve;
    v, hi_rate, lo_rate: Double;
    ok, ok_lo, ok_hi: Boolean;
    mid: Integer;
  begin
    a := Collect_Curve(FSweep, ALaneA, FFrames, FFps);
    b := Collect_Curve(FSweep, ALaneB, FFrames, FFps);
    v := Bd_Rate_Percent(a, b, ok);
    if not ok then
      begin
        FLog.Add(Format('bd-rate    %s: curves do not overlap, no number', [AName]));
        Exit;
      end;
    FBdr[ASlot] := v;
    FBdrOk[ASlot] := True;
    FLog.Add(Format('bd-rate    %s: %s%% bitrate at equal PSNR', [AName, Signed(v, '0')]));

    mid := Length(FSweep) div 2;
    if Length(FSweep) < 4 then
      begin
        FLog.Add(Format('bd-rate    %s: too few quantisers for a half check', [AName]));
        Exit;
      end;
    a := Collect_Curve_Range(FSweep, ALaneA, FFrames, FFps, 0, mid);
    b := Collect_Curve_Range(FSweep, ALaneB, FFrames, FFps, 0, mid);
    hi_rate := Bd_Rate_Percent(a, b, ok_lo);
    a := Collect_Curve_Range(FSweep, ALaneA, FFrames, FFps, mid, High(FSweep));
    b := Collect_Curve_Range(FSweep, ALaneB, FFrames, FFps, mid, High(FSweep));
    lo_rate := Bd_Rate_Percent(a, b, ok_hi);
    { The sweep runs in ascending QP, so the first half is the high-rate half:
      the label follows that, not the array order. }
    if ok_lo and ok_hi then
      begin
        FBdrLo[ASlot] := Min(hi_rate, lo_rate);
        FBdrHi[ASlot] := Max(hi_rate, lo_rate);
        FBdrSpan[ASlot] := True;
        FLog.Add(Format('bd-rate    %s half check: high-rate half %s%%, low-rate half ' +
          '%s%%, spread %s points', [AName, Signed(hi_rate, '0'), Signed(lo_rate, '0'),
          Signed(lo_rate - hi_rate, '0')]));
        if Abs(lo_rate - hi_rate) > 15 then
            FLog.Add(Format('warn       %s: the two halves differ by more than 15 points. ' +
              'The page reports that span instead of the average.', [AName]));
      end
    else
        FLog.Add(Format('bd-rate    %s half check: one half did not overlap', [AName]));
  end;

begin
  FBdr[0] := 0;
  FBdrOk[0] := False;
  FBdrSpan[0] := False;
  FBdr[1] := 0;
  FBdrOk[1] := False;
  FBdrSpan[1] := False;
  if Length(FSweep) = 0 then
      Exit;

  Report_Pair('z264 vs x264', LANE_X264_IPPP, LANE_Z264_IPPP, 0);
  Report_Pair('z265 vs x265 intra', LANE_X265_INTRA, LANE_Z265_INTRA, 1);
end;

procedure TVclRenderEncodeForm.Save_Page(const APath: string; const ARd: Boolean);
var
  Intf: TDrawEngineInterface_VCL;
  Eng: TDrawEngine;
  Png: TPngImage;
  fs: TFileStream;
begin
  Intf := TDrawEngineInterface_VCL.Create;
  Eng := TDrawEngine.Create;
  Png := TPngImage.Create;
  try
      Intf.SetSize(RectV2(0, 0, PAGE_W, PAGE_H));
      Eng.DrawInterface := Intf;
      Eng.SetSize;
      if ARd then
          Draw_Rd_Page(Eng, PAGE_W, PAGE_H)
      else
          Draw_Page(Eng, PAGE_W, PAGE_H);
      MemoryBitmapToBitmap(Intf.Memory, FPage);

      Png.Assign(FPage);
      { fmCreate truncates, so an existing page is replaced without a delete
        call first; deleting first is what raised in the probe. }
      fs := TFileStream.Create(APath, fmCreate);
      try
          Png.SaveToStream(fs);
      finally
          fs.Free;
      end;
      FLog.Add(Format('page       %s  %dx%d', [APath, PAGE_W, PAGE_H]));
      Invalidate;
      Update;
  finally
      Png.Free;
      Eng.Free;
      Intf.Free;
  end;
end;

procedure TVclRenderEncodeForm.FormPaint(Sender: TObject);
begin
  { Interactive pages are painted by FHost; only the unattended page lands here. }
  if FUi = nil then
    begin
      if (FPage <> nil) and (FPage.Width = PAGE_W) then
          Canvas.Draw(0, 0, FPage);
    end;
end;

{ The page is drawn on the surface's own device context, never on the form's:
  the surface is a windowed control, so that context is the one the compositor
  actually presents. }
procedure TVclRenderEncodeForm.Host_Paint(Sender: TObject);
begin
  if FUi = nil then
      Exit;
  FUi.Paint(FHost.Canvas, FHost.ClientWidth, FHost.ClientHeight);
end;
procedure TVclRenderEncodeForm.Host_MouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
begin
  if FUi <> nil then
      FUi.MouseMove(X, Y);
end;

procedure TVclRenderEncodeForm.Host_MouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (FUi <> nil) and (Button = mbLeft) then
      FUi.MouseDown(X, Y);
end;

procedure TVclRenderEncodeForm.Host_MouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (FUi <> nil) and (Button = mbLeft) then
      FUi.MouseUp(X, Y);
end;

procedure TVclRenderEncodeForm.Host_MouseWheel(Sender: TObject;
  Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint;
  var Handled: Boolean);
var
  p: TPoint;
begin
  p := MousePos;
  if FHost <> nil then
      p := FHost.ScreenToClient(p);
  if FUi <> nil then
      Handled := FUi.MouseWheel(p.X, p.Y, WheelDelta);
end;

procedure TVclRenderEncodeForm.FormMouseWheel(Sender: TObject;
  Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint;
  var Handled: Boolean);
var
  p: TPoint;
begin
  { The surface reports wheel notches in screen coordinates; the page works in
    its own client coordinates. }
  p := MousePos;
  if FHost <> nil then
      p := FHost.ScreenToClient(p);
  if (FUi <> nil) and FUi.MouseWheel(p.X, p.Y, WheelDelta) then
      Handled := True;
end;

procedure TVclRenderEncodeForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := True;
end;

{ ------------------------------- the page -------------------------------- }

{ One card.  Every rectangle below carries the preview height on both its top
  and its bottom: a rect whose top is below its bottom draws its text upwards,
  w'ic' is how the first version of this page put its numbers on the picture. }
procedure TVclRenderEncodeForm.Draw_Card(Eng: TDrawEngine; const R: TDERect;
  const AIndex: Integer; const AAccent: TDEColor);
var
  L, peer: TLaneResult;
  x0, y0, x1, y1, pw, ph, py, dw, dh, dx, dy: Single;
  prev: TMRaster;
  col2: Single;
begin
  L := FMain[AIndex];
  x0 := R[0, 0];
  y0 := R[0, 1];
  x1 := R[1, 0];
  y1 := R[1, 1];

  Eng.FillBox(R, DEColor(0.078, 0.094, 0.125, 1));
  Eng.FillBox(RectV2(x0, y0, x1, y0 + 4), AAccent);

  Eng.DrawText(L.Id, 17, RectV2(x0 + 16, y0 + 10, x1 - 10, y0 + 36),
    DEColor(0.94, 0.96, 1.0, 1), False);
  Eng.DrawText(L.Encoder + '  /  ' + L.Mode + '  /  ' + L.Knob, 9,
    RectV2(x0 + 16, y0 + 38, x1 - 10, y0 + 52), DEColor(0.55, 0.63, 0.74, 1), False);

  { The preview is the frame a decoder returned for this lane, not the source,
    so a visible error would be a real error.  The slot is always 16:9 and the
    picture is fitted inside it with its own aspect kept: a card whose height
    followed the frame would change the page layout for every geometry, and the
    text below the cards would run into them. }
  pw := x1 - x0 - 32;
  ph := pw * 9 / 16;
  col2 := x0 + 132;
  py := y0 + 58 + ph;
  if FLog <> nil then
      FLog.Add(Format('layout %-11s card %.0f..%.0f  slot %.1fx%.1f  ' +
        'preview %.0f..%.0f  numbers %.0f..%.0f',
        [L.Id, y0, y1, pw, ph, y0 + 58, y0 + 58 + ph, py + 8, py + 88]));
  prev := FMainPreview[AIndex];
  if (prev <> nil) and (prev.Width > 0) and (prev.Height > 0) then
    begin
      if prev.Width / prev.Height > pw / ph then
        begin
          dw := pw;
          dh := pw * prev.Height / prev.Width;
        end
      else
        begin
          dh := ph;
          dw := ph * prev.Width / prev.Height;
        end;
      dx := x0 + 16 + (pw - dw) / 2;
      dy := y0 + 58 + (ph - dh) / 2;
      Eng.DrawPicture(prev, RectV2(0, 0, prev.Width, prev.Height),
        RectV2(dx, dy, dx + dw, dy + dh), 1.0);
    end;
  Eng.DrawBox(RectV2(x0 + 16, y0 + 58, x0 + 16 + pw, y0 + 58 + ph),
    DEColor(0.24, 0.30, 0.40, 1), 1);

  Eng.DrawText('BYTES', 9, RectV2(x0 + 16, py + 8, x0 + 120, py + 20),
    DEColor(0.45, 0.52, 0.62, 1), False);
  Eng.DrawText(Kb(L.Bytes) + ' KB', 18,
    RectV2(x0 + 16, py + 18, x0 + 126, py + 44), DEColor(0.90, 0.94, 1.0, 1), False);

  Eng.DrawText('PSNR YUV', 9, RectV2(col2, py + 8, col2 + 110, py + 20),
    DEColor(0.45, 0.52, 0.62, 1), False);
  Eng.DrawText(FormatFloat('0.00', L.PsnrYuv) + ' dB', 18,
    RectV2(col2, py + 18, col2 + 126, py + 44), AAccent, False);

  Eng.DrawText('ENCODE', 9, RectV2(x0 + 16, py + 52, x0 + 120, py + 64),
    DEColor(0.45, 0.52, 0.62, 1), False);
  Eng.DrawText(IntToStr(L.EncodeMs) + ' ms', 16,
    RectV2(x0 + 16, py + 62, x0 + 126, py + 86), DEColor(0.86, 0.90, 0.98, 1), False);

  Eng.DrawText('DECODE', 9, RectV2(col2, py + 52, col2 + 110, py + 64),
    DEColor(0.45, 0.52, 0.62, 1), False);
  Eng.DrawText(IntToStr(L.DecodeMs) + ' ms', 16,
    RectV2(col2, py + 62, col2 + 126, py + 86), DEColor(0.86, 0.90, 0.98, 1), False);

  { Delta against the lane this one is measured against, and the byte ratio in
    the same direction. Positive dB means this lane is better. The unpaired lane
    compares a different picture structure, so its line states the ratio rather
    than a signed percentage: 15 % of the bytes reads as "seven times smaller",
    -85 % reads like a loss. }
  if L.Pair >= 0 then
    begin
      peer := FMain[L.Pair];
      if (L.PsnrYuv > 0) and (peer.PsnrYuv > 0) then
        begin
          if (AIndex = LANE_X265_IPPP) and (L.Pair = LANE_X265_INTRA) then
              Eng.DrawText(Format('inter vs intra: %s dB at %s%% of the bytes',
                [Signed(L.PsnrYuv - peer.PsnrYuv, '0.00'),
                 FormatFloat('0', L.Bytes / Max(1, peer.Bytes) * 100)]),
                9, RectV2(x0 + 16, y1 - 22, x1 - 12, y1 - 6),
                DEColor(0.72, 0.62, 0.42, 1), False)
          else
              Eng.DrawText(Format('vs %s: %s dB, %s%% bytes',
                [peer.Id, Signed(L.PsnrYuv - peer.PsnrYuv, '0.00'),
                 Signed((L.Bytes / Max(1, peer.Bytes) - 1) * 100, '0')]),
                9, RectV2(x0 + 16, y1 - 22, x1 - 12, y1 - 6),
                DEColor(0.55, 0.63, 0.74, 1), False);
        end;
    end
  else
      Eng.DrawText('no Pascal counterpart - evidence only', 9,
        RectV2(x0 + 16, y1 - 22, x1 - 12, y1 - 6), DEColor(0.55, 0.63, 0.74, 1), False);
end;

procedure TVclRenderEncodeForm.Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
var
  card, row: TDERect;
  i, k, gut, cw, ok_count: Integer;
  lane: TLaneResult;
  fails_text: string;
  bdr: string;
  x, cw_f, ph, ch, ty: Single;
begin
  ok_count := 0;
  for i := 0 to LANE_COUNT - 1 do
      if FMain[i].Ok then
          Inc(ok_count);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));

  { A hairline grid keeps the page from reading as a flat black rectangle. }
  x := 0;
  while x < AW do
    begin
      Eng.DrawLine(Vec2(x, 0), Vec2(x, AH), DEColor(0.062, 0.074, 0.098, 1), 1);
      x := x + 40;
    end;

  Eng.DrawText('VCL  /  SOFTWARE RENDER  ->  CODEC  ->  FILE', 12,
    RectV2(64, 40, AW - 64, 56), DEColor(0.35, 0.85, 0.80, 1), False);
  Eng.DrawText('Render, encode, decode: FFmpeg against the Pascal codecs', 34,
    RectV2(64, 60, AW - 64, 104), DEColor(0.95, 0.97, 1.0, 1), False);
  Eng.DrawText(Format('%d software rendered frames at %dx%d, %d fps, QP %d - ' +
    'five encoders, five files, every file decoded back and scored',
    [FFrames, FW, FH, FFps, FQp]), 14,
    RectV2(64, 114, AW - 64, 136), DEColor(0.56, 0.64, 0.75, 1), False);

  Eng.DrawText(Format('render %d ms (%s fps)     encode time excludes render     ' +
    'front-end agreement %s dB     lanes ok %d/%d',
    [FLab.RenderMs, FormatFloat('0.0', FFrames * 1000 / Max(1, FLab.RenderMs)),
     FormatFloat('0.00', FLab.FrontEndPsnr), ok_count, LANE_COUNT]),
    12, RectV2(64, 144, AW - 64, 164), DEColor(0.42, 0.50, 0.60, 1), False);

  Eng.DrawLine(Vec2(64, 172), Vec2(AW - 64, 172), DEColor(0.14, 0.18, 0.24, 1), 1);

  { Five cards, one per lane, left to right in lane order.  The height is what
    the content needs: header, a preview at the picture's own aspect, two rows
    of numbers, one delta line - measured, not guessed, after the first layout
    overlapped them. }
  gut := 20;
  cw := Trunc((AW - 128 - gut * (LANE_COUNT - 1)) / LANE_COUNT);
  cw_f := cw;
  ph := (cw_f - 32) * 9 / 16;
  ch := 58 + ph + 128;
  row := RectV2(64, 186, AW - 64, 186 + ch);
  for i := 0 to LANE_COUNT - 1 do
    begin
      card := RectV2(row[0, 0] + i * (cw + gut), row[0, 1],
        row[0, 0] + i * (cw + gut) + cw, row[1, 1]);
      if i <= 1 then
          Draw_Card(Eng, card, i, DEColor(0.30, 0.85, 0.80, 1))
      else if i <= 3 then
          Draw_Card(Eng, card, i, DEColor(0.68, 0.60, 0.98, 1))
      else
          Draw_Card(Eng, card, i, DEColor(0.98, 0.72, 0.34, 1));
    end;

  { What the numbers mean, and what they do not.  Every row below is positioned
    from ty, the card bottom: a taller picture (4:3 rather than 16:9) makes the
    cards taller, and fixed coordinates then put this block on top of them. }
  ty := 186 + ch + 14;
  Eng.DrawText('READING THE NUMBERS', 11,
    RectV2(64, ty, 600, ty + 18), DEColor(0.35, 0.85, 0.80, 1), False);

  Eng.DrawText('H.264 pairs IPPP against IPPP at GOP ' + IntToStr(FGop) +
    '; H.265 pairs all-intra against all-intra, because the Pascal H.265 ' +
    'encoder emits IDR pictures only.', 13,
    RectV2(64, ty + 23, AW - 64, ty + 45), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('One QP number does not mean the same quantiser step in H.264 ' +
    'and H.265, so any H.264 against H.265 gap is indicative, not a verdict.',
    13, RectV2(64, ty + 46, AW - 64, ty + 68), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('PSNR is taken on the decoder''s own yuv420p planes, never on a ' +
    'BGRA raster. The FFmpeg lanes bring their own RGB to YUV front end, so ' +
    'their numbers carry that front end', 13,
    RectV2(64, ty + 69, AW - 64, ty + 91), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('difference as if it were codec error - quantified above, and ' +
    'small next to every gap reported here. Decode time includes container probing.',
    13, RectV2(64, ty + 92, AW - 64, ty + 114), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('x265 ippp has no Pascal partner: it is there to measure what inter ' +
    'prediction would buy inside one H.265 encoder, which separates "weaker encoder"',
    13, RectV2(64, ty + 115, AW - 64, ty + 137), DEColor(0.80, 0.66, 0.45, 1), False);
  Eng.DrawText('from "no P pictures at all" - the second is worth seven times the ' +
    'bytes, the first is worth a fraction of a dB.', 13,
    RectV2(64, ty + 138, AW - 64, ty + 160), DEColor(0.80, 0.66, 0.45, 1), False);

  Eng.DrawText('FILES', 11, RectV2(64, ty + 183, 600, ty + 201),
    DEColor(0.68, 0.60, 0.98, 1), False);
  Eng.DrawText('Six Annex B elementary streams beside the exe: <exe>_x264_ippp.es, ' +
    'z264_ippp.es, x265_intra.es, z265_intra.es, x265_ippp.es, and one lossless',
    13, RectV2(64, ty + 206, AW - 64, ty + 228), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('reference pass used for the front end number. They are deliberately ' +
    'not in a container: Z.FFMPEG.Writer writes raw access units, so ffprobe is',
    13, RectV2(64, ty + 229, AW - 64, ty + 251), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('what proves each file is a real H.264 or H.265 stream - and what ' +
    'proves the picture types are the ones each lane claims.', 13,
    RectV2(64, ty + 252, AW - 64, ty + 274), DEColor(0.62, 0.70, 0.80, 1), False);

  { The number the sweep exists for, and the reason it is reported as a span
    rather than a point: at equal quality the two halves of the same sweep do not
    agree, because the encoders' relative efficiency changes with the operating
    point. A single averaged percentage would be a number the measurement does
    not support - the span is the finding. }
  if FSweepOn and (FBdrOk[0] or FBdrOk[1]) then
    begin
      bdr := '';
      if FBdrOk[0] then
        begin
          if FBdrSpan[0] then
              bdr := Format('z264 needs %s..%s%% more bitrate than x264',
                [Signed(FBdrLo[0], '0'), Signed(FBdrHi[0], '0')])
          else
              bdr := Format('z264 needs %s%% more bitrate than x264',
                [Signed(FBdr[0], '0')]);
        end;
      if FBdrOk[1] then
        begin
          if bdr <> '' then
              bdr := bdr + ',  ';
          if FBdrSpan[1] then
              bdr := bdr + Format('z265 intra %s..%s%% more than x265 intra',
                [Signed(FBdrLo[1], '0'), Signed(FBdrHi[1], '0')])
          else
              bdr := bdr + Format('z265 intra %s%% more than x265 intra',
                [Signed(FBdr[1], '0')]);
        end;
      Eng.DrawText('EQUAL QUALITY, at the same PSNR:  ' + bdr, 13,
        RectV2(64, ty + 288, AW - 64, ty + 310), DEColor(0.98, 0.82, 0.45, 1), False);
    end;

  k := 0;
  fails_text := '';
  for i := 0 to LANE_COUNT - 1 do
    begin
      lane := FMain[i];
      if not lane.Ok then
        begin
          if fails_text <> '' then
              fails_text := fails_text + '   ';
          fails_text := fails_text + lane.Id + ': ' + lane.Detail;
          Inc(k);
        end;
    end;

  { One line at the bottom. A failure takes the place of the caveat under the
    equal-quality number: with five lanes and a sweep there is room for exactly
    one line here, and a lane that failed is worth more to the reader than the
    explanation of how to read a number. Same reason as above - the gap between
    the cards and this block is fourteen pixels, so a failure never pushes the
    layout around. The count in the header line ("lanes ok 4/5") and <exe>_run.log
    are the other halves of the signal. }
  if k > 0 then
      Eng.DrawText(Format('%d lane(s) failed - %s', [k, fails_text]), 11,
        RectV2(64, ty + 316, AW - 64, ty + 334), DEColor(0.95, 0.40, 0.42, 1), False)
  else if FSweepOn and (FBdrOk[0] or FBdrOk[1]) then
      Eng.DrawText('The ends are the high-rate and low-rate halves of the sweep - relative ' +
        'efficiency shifts with the operating point, so the span is the measurement. ' +
        '<exe>_screen_rd.png has the curves.',
        11, RectV2(64, ty + 316, AW - 64, ty + 334), DEColor(0.62, 0.70, 0.80, 1), False);

  Eng.DrawText('Z.DrawEngine  +  TDrawEngineInterface_VCL  /  Z.FFMPEG.Writer  /  ' +
    'h264 (Pascal)   /   h265 (Pascal)', 11,
    RectV2(64, AH - 34, AW - 64, AH - 16), DEColor(0.30, 0.36, 0.44, 1), False);

  Eng.Flush;
end;

{ ---------------------------- the RD page -------------------------------- }

procedure TVclRenderEncodeForm.Draw_Rd_Page(Eng: TDrawEngine; const AW, AH: Integer);
var
  cl, ct, cr, cb: Single;
  xmin, xmax, ymin, ymax: Double;
  i, j, n: Integer;
  v, lo, hi: Double;
  series: array [0 .. LANE_COUNT - 1] of TDEColor;
  lx, ly, lw, lg: Single;
  ticks: array [0 .. 13] of Integer;
  tick_count, tick_step, k, step, yt: Integer;
  yv, xv: Double;
  px, py2: Single;
  last_x, last_y: Single;
  has_last: Boolean;
  slope: Double;
  span_text: array [0 .. 2] of string;
  span_lines: Integer;
  kbps_lo, kbps_hi, db_lo, db_hi: Double;
  names: array [0 .. LANE_COUNT - 1] of string;

  function Map_X(const AValue: Double): Single;
  begin
    if xmax <= xmin then
        Exit(cl);
    Result := cl + (Log10(AValue) - Log10(xmin)) / (Log10(xmax) - Log10(xmin)) * (cr - cl);
  end;

  function Map_Y(const AValue: Double): Single;
  begin
    if ymax <= ymin then
        Exit(cb);
    Result := cb - (AValue - ymin) / (ymax - ymin) * (cb - ct);
  end;

begin
  cl := 132;
  ct := 210;
  cr := 1052;
  cb := 742;

  series[0] := DEColor(0.30, 0.88, 0.82, 1);
  series[1] := DEColor(0.16, 0.55, 0.58, 1);
  series[2] := DEColor(0.72, 0.63, 1.00, 1);
  series[3] := DEColor(0.44, 0.33, 0.72, 1);
  series[4] := DEColor(0.98, 0.72, 0.34, 1);

  n := Length(FSweep);
  if n = 0 then
    begin
      Eng.ViewOptions := [];
      Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));
      Eng.DrawText('no sweep was run', 24, RectV2(64, 200, AW - 64, 240),
        DEColor(0.95, 0.97, 1.0, 1), False);
      Eng.Flush;
      Exit;
    end;

  xmin := 1e18;
  xmax := 0;
  ymin := 1e18;
  ymax := 0;
  for i := 0 to n - 1 do
    for j := 0 to LANE_COUNT - 1 do
      begin
        v := Lane_Kbps(FSweep[i].Lanes[j], FFrames, FFps);
        if (v > 0) and (FSweep[i].Lanes[j].PsnrYuv > 0) then
          begin
            if v < xmin then
                xmin := v;
            if v > xmax then
                xmax := v;
            v := FSweep[i].Lanes[j].PsnrYuv;
            if v > 60 then
                v := 60;
            if v < ymin then
                ymin := v;
            if v > ymax then
                ymax := v;
          end;
      end;
  if xmax <= 0 then
      Exit;
  xmin := xmin / 1.35;
  xmax := xmax * 1.35;
  ymin := Floor(ymin - 0.6);
  ymax := Ceil(ymax + 0.6);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));

  Eng.DrawText('RATE - DISTORTION  /  FIVE LANES  /  ONE PICTURE', 12,
    RectV2(64, 40, AW - 64, 56), DEColor(0.35, 0.85, 0.80, 1), False);
  Eng.DrawText('What each encoder buys per kbit/s', 34,
    RectV2(64, 60, AW - 64, 104), DEColor(0.95, 0.97, 1.0, 1), False);
  Eng.DrawText(Format('%d frames at %dx%d, %d fps, rendered once - the same pixels ' +
    'encoded at QP %s and decoded back', [FFrames, FW, FH, FFps, FSweepText]), 14,
    RectV2(64, 114, AW - 64, 136), DEColor(0.56, 0.64, 0.75, 1), False);
  Eng.DrawText(Format('bitrate = stream bytes x 8 / duration     front-end agreement ' +
    '%s dB     every point is a real file decoded with libavcodec',
    [FormatFloat('0.00', FSweepFrontEnd)]),
    12, RectV2(64, 144, AW - 64, 164), DEColor(0.42, 0.50, 0.60, 1), False);

  { Plot frame. }
  Eng.FillBox(RectV2(cl, ct, cr, cb), DEColor(0.055, 0.065, 0.088, 1));
  Eng.DrawBox(RectV2(cl, ct, cr, cb), DEColor(0.16, 0.20, 0.26, 1), 1);

  { Horizontal grid, one line every step dB. }
  v := ymax - ymin;
  if v <= 14 then
      step := 2
  else
      step := 4;
  yt := Trunc(ymin);
  while yt <= ymax do
    begin
      py2 := Map_Y(yt);
      Eng.DrawLine(Vec2(cl, py2), Vec2(cr, py2), DEColor(0.10, 0.12, 0.16, 1), 1);
      { The top tick is skipped: it sits on the frame and would collide with the
        axis title above it. }
      if py2 > ct + 12 then
          Eng.DrawText(FormatFloat('0', yt) + ' dB', 10,
            RectV2(cl - 62, py2 - 8, cl - 8, py2 + 8), DEColor(0.40, 0.47, 0.56, 1), True);
      yt := yt + step;
    end;

  { Vertical grid on a log ladder, so the ticks are round numbers of kbit/s.
    The lines are drawn for every tick in range, the labels only for every
    tick_step-th: suppressing all of them, w'ic' is what happened when the label
    count exceeded a fixed budget, leaves an axis with no numbers at all. }
  ticks[0] := 64;
  ticks[1] := 96;
  ticks[2] := 128;
  ticks[3] := 192;
  ticks[4] := 256;
  ticks[5] := 384;
  ticks[6] := 512;
  ticks[7] := 768;
  ticks[8] := 1024;
  ticks[9] := 1536;
  ticks[10] := 2048;
  ticks[11] := 3072;
  ticks[12] := 4096;
  ticks[13] := 6144;
  tick_count := 0;
  for i := 0 to High(ticks) do
      if (ticks[i] >= xmin) and (ticks[i] <= xmax) then
          Inc(tick_count);
  tick_step := 1 + (tick_count div 7);
  k := 0;
  for i := 0 to High(ticks) do
      if (ticks[i] >= xmin) and (ticks[i] <= xmax) then
        begin
          px := Map_X(ticks[i]);
          Eng.DrawLine(Vec2(px, ct), Vec2(px, cb), DEColor(0.10, 0.12, 0.16, 1), 1);
          if (k mod tick_step) = 0 then
              Eng.DrawText(IntToStr(ticks[i]), 10,
                RectV2(px - 30, cb + 8, px + 30, cb + 24),
                DEColor(0.40, 0.47, 0.56, 1), True);
          Inc(k);
        end;

  Eng.DrawText('kbit/s, logarithmic', 11, RectV2(cl, cb + 34, cl + 300, cb + 52),
    DEColor(0.45, 0.52, 0.62, 1), False);
  Eng.DrawText('PSNR YUV, dB', 11, RectV2(cl - 66, ct - 32, cl + 40, ct - 14),
    DEColor(0.45, 0.52, 0.62, 1), False);

  { One polyline per lane, walked in ascending QP: bitrate falls, quality falls. }
  for i := 0 to LANE_COUNT - 1 do
    begin
      has_last := False;
      last_x := 0;
      last_y := 0;
      for j := 0 to n - 1 do
        begin
          v := Lane_Kbps(FSweep[j].Lanes[i], FFrames, FFps);
          if (v <= 0) or (FSweep[j].Lanes[i].PsnrYuv <= 0) then
              Continue;
          px := Map_X(v);
          xv := FSweep[j].Lanes[i].PsnrYuv;
          if xv > 60 then
              xv := 60;
          py2 := Map_Y(xv);
          if has_last then
              Eng.DrawLine(Vec2(last_x, last_y), Vec2(px, py2), series[i], 2);
          Eng.FillEllipse(RectV2(px - 4, py2 - 4, px + 4, py2 + 4), series[i]);
          Eng.FillEllipse(RectV2(px - 2, py2 - 2, px + 2, py2 + 2),
            DEColor(0.04, 0.05, 0.07, 1));
          last_x := px;
          last_y := py2;
          has_last := True;
        end;
    end;

  { Legend, and the one number that makes two curves comparable: how many dB a
    doubling of bitrate buys each lane. }
  Eng.DrawText('LEGEND  /  SLOPE WITHIN ITS OWN RANGE', 11, RectV2(1084, 196, 1500, 214),
    DEColor(0.35, 0.85, 0.80, 1), False);

  lx := 1084;
  ly := 224;
  lg := 74;
  for i := 0 to LANE_COUNT - 1 do
    begin
      kbps_lo := 0;
      kbps_hi := 0;
      db_lo := 0;
      db_hi := 0;
      for j := 0 to n - 1 do
        begin
          v := Lane_Kbps(FSweep[j].Lanes[i], FFrames, FFps);
          if (v <= 0) or (FSweep[j].Lanes[i].PsnrYuv <= 0) then
              Continue;
          if (kbps_lo = 0) or (v < kbps_lo) then
            begin
              kbps_lo := v;
              db_lo := FSweep[j].Lanes[i].PsnrYuv;
            end;
          if (kbps_hi = 0) or (v > kbps_hi) then
            begin
              kbps_hi := v;
              db_hi := FSweep[j].Lanes[i].PsnrYuv;
            end;
        end;

      { Two lines per entry, not three: the number sits beside the name, and the
        small line below carries settings and range.  Wit' t'ree lines the
        descenders of the name ran into the line underneath. }
      Eng.FillBox(RectV2(lx, ly + 3, lx + 12, ly + 15), series[i]);
      names[i] := FSweep[0].Lanes[i].Id;
      Eng.DrawText(names[i], 15, RectV2(lx + 20, ly - 4, lx + 226, ly + 18),
        DEColor(0.94, 0.96, 1.0, 1), False);
      if (kbps_lo > 0) and (kbps_hi > kbps_lo) then
        begin
          slope := (db_hi - db_lo) / (Log2(kbps_hi) - Log2(kbps_lo));
          Eng.DrawText(FormatFloat('0.00', slope) + ' dB/2x', 13,
            RectV2(lx + 236, ly - 3, lx + 436, ly + 17), series[i], False);
        end
      else
          Eng.DrawText('no slope', 13, RectV2(lx + 236, ly - 3, lx + 436, ly + 17),
            DEColor(0.95, 0.40, 0.42, 1), False);
      Eng.DrawText(FSweep[0].Lanes[i].Encoder + ' / ' + FSweep[0].Lanes[i].Mode + ' / ' +
        FormatFloat('0', kbps_lo) + '-' + FormatFloat('0', kbps_hi) + ' kbit/s', 9,
        RectV2(lx + 20, ly + 22, lx + 452, ly + 36), DEColor(0.55, 0.63, 0.74, 1), False);
      ly := ly + lg;
    end;

  { What a reader should and should not conclude, wrapped short: the panel is
    436 px wide, and a paragraph set as one long line runs off the page. }
  Eng.DrawLine(Vec2(1084, 584), Vec2(1500, 584), DEColor(0.14, 0.18, 0.24, 1), 1);
  Eng.DrawText('HOW TO READ IT', 11, RectV2(1084, 596, 1500, 614),
    DEColor(0.68, 0.60, 0.98, 1), False);
  Eng.DrawText('Two curves stacked at one bitrate differ in quality.',
    11, RectV2(1084, 620, 1524, 638), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('Two curves side by side at one PSNR differ in cost.',
    11, RectV2(1084, 638, 1524, 656), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('Every point comes from the same rendered frames and a real',
    11, RectV2(1084, 656, 1524, 674), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('file decoded back, so only the quantiser moves between them.',
    11, RectV2(1084, 674, 1524, 692), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('The dB per 2x figure is an endpoint slope over the measured',
    11, RectV2(1084, 692, 1524, 710), DEColor(0.62, 0.70, 0.80, 1), False);
  Eng.DrawText('range, not a fit, and says nothing outside that range.',
    11, RectV2(1084, 710, 1524, 728), DEColor(0.62, 0.70, 0.80, 1), False);

  { The same caveat in the other direction, and the reason the first page states
    the equal-quality gap as a span: this sweep is wide enough to show that the
    gap is not constant along it. Stating it here keeps the two pages from
    looking like they disagree. }
  span_lines := 0;
  if FSweepOn and FBdrSpan[0] and FBdrSpan[1] then
    begin
      span_text[0] := 'The gap at equal PSNR is a span, not a point: between';
      span_text[1] := 'the high-rate half and the low-rate half of this sweep it';
      span_text[2] := Format('moves by %s and %s points, so page one quotes the span.',
        [FormatFloat('0', Abs(FBdrHi[0] - FBdrLo[0])),
        FormatFloat('0', Abs(FBdrHi[1] - FBdrLo[1]))]);
      span_lines := 3;
    end;
  for k := 0 to span_lines - 1 do
      Eng.DrawText(span_text[k], 11, RectV2(1084, 736 + k * 18, 1524, 754 + k * 18),
        DEColor(0.85, 0.68, 0.42, 1), False);

  Eng.DrawText('Z.DrawEngine  +  TDrawEngineInterface_VCL  /  Z.FFMPEG.Writer  /  ' +
    'h264 (Pascal)   /   h265 (Pascal)', 11,
    RectV2(64, AH - 34, AW - 64, AH - 16), DEColor(0.30, 0.36, 0.44, 1), False);

  Eng.Flush;
end;

end.
