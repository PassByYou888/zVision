unit _900_FFmpegVsPascalCodecFrm;

{
  CODEC COMPARE LAB - the page (demo 900)
  =======================================

  WHAT THE PAGE SHOWS
  -------------------
  Six lanes, three pairs, one source.  Each cell is the picture a decoder
  recovered from that lane's own bitstream at frame 40, with the lane's byte
  count, cost per pixel, encode time and decoded quality underneath.

    column 0   H.264, IPPP        libx264  against  the Pascal encoder
    column 1   H.264, all intra   libx264  against  the Pascal encoder
    column 2   H.265, all intra   libx265  against  the Pascal encoder

  WHY THE PAIRS ARE SHAPED THIS WAY
  ---------------------------------
  The Pascal H.265 encoder writes IDR pictures only, so a comparison against a
  library that emits P frames would be measuring picture structure as much as
  coding efficiency.  Pairs are therefore structure matched.  Comparing the
  H.264 column against the H.265 column is still useful, but a QP number does
  not denote the same quantiser step in the two standards, so that column is
  printed last and the footer says what it is and is not.

  WHERE THE NUMBERS COME FROM
  ---------------------------
  Every PSNR on this page is computed in the yuv420p domain: the decoder output
  is taken from TFFMPEG_Reader.Decoded_Frame before any colour conversion, and
  compared with the single 4:2:0 conversion of the source that both Pascal
  encoders were fed.  No number here has travelled through RGB twice.

  A run is only meaningful when every lane reports the expected decoded frame
  count and the H.265 reconstruction matches its own bitstream bit for bit; the
  status log carries those checks and the page refuses to look calm about a
  lane that failed - it prints the failure into the cell.

  AUTOMATION
  ----------
  The page is a fixed experiment, not a clock driven animation: PhaseCount is
  1, so a capture at any phase is the same experiment.  Encoder work streams to
  --work-dir (default: a run folder next to the exe) and the PNG and
  status.log are written by the shared host.
}

interface

uses
  System.SysUtils,
  System.Types,
  System.UITypes,
  System.Classes,
  System.StrUtils,
  System.Variants,
  System.Math,
  System.Math.Vectors,
  System.Diagnostics,
  FMX.Types,
  FMX.Controls,
  FMX.Controls.Presentation,
  FMX.Forms,
  FMX.Graphics,
  FMX.Dialogs,
  FMX.Objects,
  FMX.StdCtrls,
  Z.Core,
  Z.MemoryStream,
  Z.Geometry2D,
  Z.MemoryRaster,
  Z.DrawEngine,
  Z.DrawEngine.FMX,
  Z.FFMPEG,
  _900_MotionDemo.Chrome,
  _900_MotionDemo.Host,
  _900_CodecCompare.Lanes;

type
  TCodecCompareScene = class;

  { Runs the six lanes away from the UI thread and hands every stage and every
    finished lane back through Synchronize, so the window keeps painting while
    the encoders work.  The lab itself is created inside the thread: it builds
    the source frames and opens codecs, and none of that belongs on the thread
    that has to keep the page alive. }
  TCodecWorker = class(TThread)
  private
    FScene: TCodecCompareScene;
    FLabRef: TCodecLab;
    FErr: string;
  protected
    procedure Execute; override;
  public
    constructor Create(const AScene: TCodecCompareScene);
    { Asks the lane in flight to finish and the rest to be skipped. }
    function Cancel_Requested: Boolean;
    { The stage line is a string the painter reads, so it may only be written on
      the thread that paints: every notice is relayed through Synchronize
      instead of the worker touching the field itself. }
    procedure Stage_Relay(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Relay(const AIndex: Integer; const AL: TLaneResult);
  end;

  TCodecCompareScene = class(TDemoScene)
  private
    FLab: TCodecLab;
    FSlots: array [0 .. LANE_COUNT - 1] of TRasterSlot;
    FWorkDir: string;
    { Everything this executable writes is named from this: no absolute path is
      compiled in and no file lands outside the executable's own folder. }
    FFilePrefix: string;
    FBuildMs: Int64;
    FLoadError: string;
    FBuilt: Boolean;

    { What the page shows while a run is in flight: a copy of each lane as it
      lands, so the encoders never touch the fields the painter reads. }
    FPub: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FPubAny: Boolean;
    FWorker: TCodecWorker;
    FQpValue: Integer;
    FHotLane, FSelLane, FPageIndex: Integer;
    FRunning: Boolean;
    FStage: string;
    FStageNo, FStageTotal: Integer;
    FSpinner: Integer;
    FStarted: TStopwatch;
    FStatus: string;
    FAutoMode: Boolean;
    FQpDrag: Boolean;
    { A one line trace of the last thing the run did, copied into the ui log by
      the form, so a run leaves a readable account behind. }
    FTraceText: string;

    { Hit areas, laid out by the painter and reused by the mouse, so a click can
      never disagree with what was drawn. }
    FRunRect, FStopRect, FResetRect, FQpRect, FTabsRect: TDERect;
    FQpMinusRect, FQpPlusRect, FTabLanesRect, FTabMetricsRect: TDERect;
    { The metrics rows are laid out once by the painter and hit tested by the mouse. }
    FRowTop, FRowH: Single;
    FHotButton: Integer;
    FCellArea: TDERect;
    FWantSave: Boolean;

    function Cell_Rect(const ABody: TDERect; const AColumn, ARow: Integer): TDERect;
    procedure Build_Once;
    function Lane_Foot1(const L: TLaneResult): string;
    function Lane_Foot2(const L: TLaneResult): string;
    function Ratio_Text(const ANum, ADen: Int64): string;
    procedure Draw_Toolbar(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Strip(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Detail(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Metrics(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Rd(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Cells(D: TDrawEngine; const AR: TDERect);
    function Measured_Count: Integer;
    procedure Clear_Publication;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Report(const ALog: TStrings); override;

    { Interaction surface.  The form forwards every mouse and key event here and
      the scene decides what it means, exactly as the painter does. }
    procedure Set_Auto(const AValue: Boolean);
    procedure Start_Run;
    procedure Stop_Run;
    procedure Tick;
    function Mouse_Move(const X, Y: Single): Boolean;
    function Mouse_Down(const X, Y: Single): Boolean;
    function Mouse_Up(const X, Y: Single): Boolean;
    function Mouse_Wheel(const ADelta: Integer): Boolean;
    function Key_Down(var AKey: Word): Boolean;

    { One line of state: what a scripted click is expected to have changed. }
    function Snapshot: string;

    { The last thing the run did, for the ui log. }
    property Trace_Text: string read FTraceText;

    { S sets a flag instead of calling the form: the scene has no handle on it. }
    function Take_Save_Request: Boolean;
    function Work_Path(const AName: string): string;
    property File_Prefix: string read FFilePrefix;
    procedure Set_Status(const AText: string);

    { Called from the worker through Synchronize. }
    procedure Stage_Notice(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Notice(const AIndex: Integer; const AL: TLaneResult);
    procedure Run_Done(const ALab: TCodecLab; const AMs: Int64; const AErr: string);
  end;

  T_900_FFmpegVsPascalCodecForm = class(TForm)
    pbScene: TPaintBox;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure pbScenePaint(Sender: TObject; Canvas: TCanvas);
    procedure Timer1Timer(Sender: TObject);
    { Every pointer and key event goes to the scene, which decides what it
      means with the same rectangles the painter used. }
    procedure pbSceneMouseMove(Sender: TObject; Shift: TShiftState; X,
      Y: Single);
    procedure pbSceneMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure pbSceneMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure FormKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char;
      Shift: TShiftState);
    procedure pbSceneMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; var Handled: Boolean);
  private
    FScene: TCodecCompareScene;
    FHost: TMotionDemoHost;
    { Every pointer and key event is written here when --ui-log is given: from
      outside, a click that landed nowhere looks exactly like one that worked. }
    FLog: TStringList;
    FLastKey: Word;
    FLastKeyTick: Cardinal;
    FLastTrace: string;
    function Save_View(const APath: string): Boolean;
    function GetExitCode: Integer;
    procedure Log_Ui(const AText: string);
  public
    function RunAutomation: Boolean;
    property ExitCode: Integer read GetExitCode;
  end;

var
  _900_FFmpegVsPascalCodecForm: T_900_FFmpegVsPascalCodecForm;

implementation

{$R *.fmx}

const
  LANE_TITLE: array [0 .. LANE_COUNT - 1] of string = (
    'X264  IPPP',
    'Z264  IPPP',
    'X264  INTRA',
    'Z264  INTRA',
    'X265  INTRA',
    'Z265  INTRA');

  { What each lane actually is.  A comparison page that does not state the
    configuration of every lane is asking to be misread. }
  LANE_NOTE: array [0 .. LANE_COUNT - 1] of string = (
    'libx264, GOP 12, P frames predicted from the reconstruction',
    'h264 (Pascal), key interval 12, deblocking on',
    'libx264, key interval 1: every picture coded intra',
    'h264 (Pascal), key interval 1',
    'libx265, key interval 1 - QP index is not comparable with H.264',
    'h265 (Pascal), IDR only by design, deblocking off');

  { Height of the summary strip above the six cells. }
  STAT_BAND = 96;

  { The live lab's own bands: the toolbar that holds the quantiser and the run
    buttons, and the strip that opens up when a lane is selected. }
  TOOL_H = 56;
  DETAIL_H = 104;

  { The quantiser range the lab has always swept.  Named here because the
    toolbar, the drag, the wheel and the key handler must agree exactly. }
  QP_MIN = 10;
  QP_MAX = 52;

{ One accent per lane, in page order.  A pair shares a family of hues so the
  eye groups the two encoders that must be read against each other.  The page
  palette is TDEColor (four singles), not TRColor, so the values are built with
  the chrome's C() helper instead of a 32 bit literal. }
function Lane_Accent(const AIndex: Integer): TDEColor;
begin
  case AIndex of
    0: Result := C(0.235, 0.784, 0.886, 1.000);   { x264 ippp  - cyan }
    1: Result := C(0.235, 0.886, 0.588, 1.000);   { z264 ippp  - green }
    2: Result := C(1.000, 0.722, 0.251, 1.000);   { x264 intra - amber }
    3: Result := C(0.886, 0.392, 0.549, 1.000);  { z264 intra - rose }
    4: Result := C(0.659, 0.471, 0.941, 1.000);  { x265 intra - violet }
    5: Result := C(0.435, 0.659, 1.000, 1.000);  { z265 intra - blue }
  else
    Result := MutedColor;
  end;
end;

function Command_Value(const AKey: string): string;
var
  I: Integer;
  S: string;
begin
  Result := '';
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      if (Length(S) > Length(AKey)) and SameText(Copy(S, 1, Length(AKey)), AKey) and
        (S[Length(AKey) + 1] = '=') then
          Result := Copy(S, Length(AKey) + 2, MaxInt);
    end;
end;

{ The FFmpeg lanes are measured against planes produced by the Pascal colour
  conversion, so their error is the codec error plus the difference between the
  two RGB -> YUV front ends.  Since the two sources of error are independent,
  subtracting the front end's mean squared error leaves the codec alone.  The
  Pascal lanes need no correction: their input *is* the reference. }
function Corrected_Psnr(const AMeasured, AFrontEnd: Double): Double;
var
  M, F: Double;
begin
  Result := AMeasured;
  if (AFrontEnd <= 0) or (AFrontEnd <= AMeasured + 0.0001) then
      Exit;
  M := 255 * 255 / Power(10, AMeasured / 10);
  F := 255 * 255 / Power(10, AFrontEnd / 10);
  if M <= F then
      Exit;
  Result := 10 * Log10(255 * 255 / (M - F));
end;

{ ------------------------------- the scene -------------------------------- }

constructor TCodecCompareScene.Create;
var
  I: Integer;
  Meta: TDemoMeta;
begin
  Meta.FileBase := '_900_FFmpegVsPascalCodec';
  Meta.Title := 'CODEC COMPARE LAB';
  Meta.Subtitle :=
    'libx264 / libx265 against the Pascal H.264 / H.265 encoders, one source';
  Meta.Description :=
    'Six structure matched lanes over 60 identical frames: bytes, bits per ' +
    'pixel, encode time, and decoded quality measured in the yuv420p domain.';

  inherited Create(Meta);

  { A fixed experiment: the clock must not change what is encoded. }
  PhaseCount := 1;

  { The executable's own folder is the only work directory: no path is compiled
    in, and a copy of the binary folder therefore behaves identically wherever
    it is placed.  --work-dir still exists for a caller that wants one. }
  FFilePrefix := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  FWorkDir := Command_Value('--work-dir');
  if FWorkDir = '' then
      FWorkDir := ExtractFilePath(ParamStr(0))
  else if ExtractFileDrive(FWorkDir) = '' then
      FWorkDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + FWorkDir;

  for I := 0 to LANE_COUNT - 1 do
      FSlots[I] := TRasterSlot.Create;
  FBuilt := False;

  { Nothing is measured and nothing is selected until the page is asked: an
    empty lab that already highlights a lane reads as if a run had happened. }
  FSelLane := -1;
  FHotLane := -1;
  FHotButton := 0;
  FPageIndex := 0;
  FQpValue := 26;
  Clear_Publication;
end;

destructor TCodecCompareScene.Destroy;
var
  I: Integer;
begin
  for I := 0 to LANE_COUNT - 1 do
      FSlots[I].Free;
  if FLab <> nil then
      FLab.Free;
  inherited Destroy;
end;

function TCodecCompareScene.Cell_Rect(const ABody: TDERect;
  const AColumn, ARow: Integer): TDERect;
var
  Col: TDERect;
begin
  Col := ColumnRect(ABody, AColumn, 3);
  Result := RowRect(Col, ARow, 2);
end;

procedure TCodecCompareScene.Build_Once;
var
  I: Integer;
  SW: TStopwatch;
begin
  if FBuilt then
      Exit;
  FBuilt := True;

  { The FFmpeg lanes need the shared libraries before the first writer is
    created.  The names resolve from the exe directory, which is why the demo
    ships next to the DLL set in ..\Binary and not elsewhere. }
  if not Load_ffmpeg('') then
    begin
      FLoadError := 'ffmpeg libraries not found next to the executable';
      Exit;
    end;

  SW := TStopwatch.StartNew;
  FLab := TCodecLab.Create(FWorkDir, FFilePrefix);
  try
    FLab.Run;
  except
    { A crash half way through must not leave the page claiming results. }
    on E: Exception do
        FLoadError := E.ClassName + ': ' + E.Message;
  end;
  FBuildMs := SW.ElapsedMilliseconds;

  for I := 0 to LANE_COUNT - 1 do
    begin
      if (FLab <> nil) and (FLab.Preview(I) <> nil) then
          FSlots[I].Invalidate;
    end;
end;

function TCodecCompareScene.Lane_Foot1(const L: TLaneResult): string;
begin
  if not L.Ok then
      Exit('ENCODE OR DECODE FAILED - see status.log');
  Result := Format('%d bytes   %.4f bpp   %d ms   %.1f fps',
    [L.Bytes, L.Bytes * 8 / (LAB_W * LAB_H * LAB_FRAMES), L.EncodeMs,
     LAB_FRAMES * 1000 / Max(1, L.EncodeMs)]);
end;

function TCodecCompareScene.Lane_Foot2(const L: TLaneResult): string;
begin
  if not L.Ok then
      Exit(L.Detail);
  Result := Format('PSNR  Y %.2f   U %.2f   V %.2f   YUV %.2f dB   (%d/%d frames)',
    [L.PsnrY, L.PsnrU, L.PsnrV, L.PsnrYuv, L.Decoded, L.Frames]);
end;

function TCodecCompareScene.Ratio_Text(const ANum, ADen: Int64): string;
begin
  if (ANum <= 0) or (ADen <= 0) then
      Exit('n/a');
  Result := Format('%.2fx bytes', [ADen / ANum]);
end;

procedure TCodecCompareScene.Render(D: TDrawEngine; const Ctx: TDemoContext);
var
  Body, Tool, Content: TDERect;
  FrontEnd: Double;
begin
  { The unattended paths measure inside the first paint, as they always have:
    a capture has nobody to press RUN.  The live window does the opposite and
    starts nothing until it is asked. }
  if FAutoMode then
      Build_Once;

  DrawHeader(D, Ctx, 'Z.FFMPEG  /  Z.H264  /  Z.H265',
    'CODEC COMPARE LAB',
    '60 identical frames, one QP index, six lanes: bytes, time, decoded quality',
    'Z.CODECS  /  H.264  +  H.265', 'SIX LANES  /  ONE SOURCE');
  Body := ContentRect(Ctx);

  Tool := RectV2(Body[0, 0], Body[0, 1], Body[1, 0], Body[0, 1] + TOOL_H);
  Draw_Toolbar(D, Tool);

  Content := RectV2(Body[0, 0], Tool[1, 1] + 10, Body[1, 0], Body[1, 1]);
  if FPageIndex = 1 then
    begin
      FCellArea := Content;
      Draw_Metrics(D, Content);
    end
  else
    begin
      Draw_Strip(D, RectV2(Content[0, 0], Content[0, 1], Content[1, 0],
        Content[0, 1] + STAT_BAND));
      FCellArea := RectV2(Content[0, 0], Content[0, 1] + STAT_BAND + 14,
        Content[1, 0], Content[1, 1]);
      if FSelLane >= 0 then
        begin
          Draw_Detail(D, RectV2(FCellArea[0, 0], FCellArea[1, 1] - DETAIL_H,
            FCellArea[1, 0], FCellArea[1, 1]));
          FCellArea := RectV2(FCellArea[0, 0], FCellArea[0, 1], FCellArea[1, 0],
            FCellArea[1, 1] - DETAIL_H - 10);
        end;
      Draw_Cells(D, FCellArea);
    end;

  FrontEnd := 0;
  if FLab <> nil then
      FrontEnd := FLab.FrontEndPsnr;
  DrawFooter(D, Ctx,
    Format('x264/x265 through Z.FFMPEG.Writer (CPU)  /  z264, z265 = the Pascal ' +
    'libraries  /  PSNR in yuv420p: decoder output against one shared 4:2:0 ' +
    'source  /  the two RGB to YUV front ends agree to %s dB',
    [FormatFloat('0.00', FrontEnd)]), 'CODEC COMPARE LAB');
end;
{ ------------------------------ the worker -------------------------------- }

constructor TCodecWorker.Create(const AScene: TCodecCompareScene);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FScene := AScene;
end;

{ The lab is built here, not in the caller: it renders sixty frames and opens
  four codecs, and the page has to keep answering the mouse while that runs.
  Everything the painter reads is handed over through Synchronize, so the two
  threads never share a structure. }
procedure TCodecWorker.Stage_Relay(const AText: string; const ANo,
  ATotal: Integer);
begin
  TThread.Synchronize(nil,
    procedure
    begin
      FScene.Stage_Notice(AText, ANo, ATotal);
    end);
end;

procedure TCodecWorker.Lane_Relay(const AIndex: Integer; const AL: TLaneResult);
begin
  TThread.Synchronize(nil,
    procedure
    begin
      FScene.Lane_Notice(AIndex, AL);
    end);
end;

procedure TCodecWorker.Execute;
var
  SW: TStopwatch;
  Err: string;
begin
  Err := '';
  FLabRef := nil;
  FErr := '';
  SW := TStopwatch.StartNew;
  try
    if not Load_ffmpeg('') then
        Err := 'ffmpeg libraries not found next to the executable'
    else
      begin
        FLabRef := TCodecLab.Create(FScene.FWorkDir, FScene.File_Prefix);
        FLabRef.QP := FScene.FQpValue;
        FLabRef.On_Stage := Stage_Relay;
        { Every lane reports as soon as it is measured, so the table fills while
          the remaining encoders are still working. }
        FLabRef.On_Lane := Lane_Relay;
        FLabRef.Run;
      end;
  except
    on E: Exception do
        Err := E.ClassName + ': ' + E.Message;
  end;

  TThread.Synchronize(nil,
    procedure
    begin
      FScene.Run_Done(FLabRef, SW.ElapsedMilliseconds, Err);
    end);

  { Run_Done only detaches this object: freeing it there would mean waiting, on
    the paint thread, for the thread that is waiting for this very call.  The
    thread therefore owns itself from here on. }
  FreeOnTerminate := True;
end;

function TCodecWorker.Cancel_Requested: Boolean;
begin
  Result := False;
  if FLabRef <> nil then
    begin
      FLabRef.Request_Cancel;
      Result := True;
    end;
end;

{ --------------------------- the interactive page -------------------------- }

procedure TCodecCompareScene.Clear_Publication;
var
  I: Integer;
begin
  FPubAny := False;
  for I := 0 to LANE_COUNT - 1 do
    begin
      FPub[I].Id := LANE_TITLE[I];
      FPub[I].Mode := '';
      FPub[I].Knob := '';
      FPub[I].Ok := False;
      FPub[I].Bytes := 0;
      FPub[I].EncodeMs := 0;
      FPub[I].Frames := 0;
      FPub[I].Decoded := 0;
      FPub[I].PsnrY := 0;
      FPub[I].PsnrU := 0;
      FPub[I].PsnrV := 0;
      FPub[I].PsnrYuv := 0;
      FPub[I].Detail := '';
    end;
end;

procedure TCodecCompareScene.Set_Auto(const AValue: Boolean);
begin
  FAutoMode := AValue;
end;

procedure TCodecCompareScene.Stage_Notice(const AText: string; const ANo,
  ATotal: Integer);
begin
  FStage := AText;
  FTraceText := 'stage ' + AText;
  FStageNo := ANo;
  FStageTotal := ATotal;
end;

procedure TCodecCompareScene.Lane_Notice(const AIndex: Integer;
  const AL: TLaneResult);
begin
  FTraceText := Format('lane %d measured ok=%s', [AIndex, BoolToStr(AL.Ok, True)]);
  if (AIndex >= 0) and (AIndex < LANE_COUNT) then
    begin
      FPub[AIndex] := AL;
      FPubAny := True;
    end;
end;

procedure TCodecCompareScene.Start_Run;
begin
  if FRunning then
      Exit;
  Clear_Publication;
  FLoadError := '';
  FStatus := '';
  FSelLane := -1;
  FHotLane := -1;
  FStage := 'starting';
  FTraceText := Format('run_start qp=%d', [FQpValue]);
  FStageNo := 0;
  FStageTotal := LANE_COUNT + 2;
  FStarted := TStopwatch.StartNew;
  FRunning := True;
  FWorker := TCodecWorker.Create(Self);
  FWorker.Start;
end;

procedure TCodecCompareScene.Stop_Run;
begin
  if (not FRunning) or (FWorker = nil) then
      Exit;
  { The lane in flight finishes - a half written bitstream measures nothing -
    but the remaining lanes are skipped. }
  if FWorker.Cancel_Requested then
      FStatus := 'stopping after the lane in flight';
  FTraceText := 'cancel_requested';
end;

procedure TCodecCompareScene.Run_Done(const ALab: TCodecLab; const AMs: Int64;
  const AErr: string);
var
  I: Integer;
begin
  FRunning := False;
  FBuildMs := AMs;
  if AErr <> '' then
      FLoadError := AErr;
  if ALab <> nil then
    begin
      { Ownership moves here: the worker is gone, so the page owns the lab and
        can read the preview rasters it holds. }
      if FLab <> nil then
          FLab.Free;
      FLab := ALab;
      for I := 0 to LANE_COUNT - 1 do
        begin
          FPub[I] := FLab.Lane(I);
          FSlots[I].Invalidate;
        end;
      FPubAny := True;
      if FLab.Cancelled then
          FStatus := 'stopped - results for the lanes that finished'
      else if FLoadError = '' then
          FStatus := Format('measured in %.1f s', [AMs / 1000]);
    end
  else if AErr <> '' then
      FStatus := 'failed: ' + AErr;
  FTraceText := Format('run_finish lanes=%d/%d status=%s',
    [Measured_Count, LANE_COUNT, FStatus]);
  { Detach, never wait: this call is running on the paint thread and the worker
    is parked in the Synchronize that delivered it.  The worker frees itself
    once Execute returns. }
  FWorker := nil;
end;

procedure TCodecCompareScene.Tick;
begin
  Inc(FSpinner);
end;

{ ------------------------------- the toolbox ------------------------------ }

procedure TCodecCompareScene.Draw_Toolbar(D: TDrawEngine; const AR: TDERect);
var
  L, R, T_, B, Mid, Knob, TrackX0, TrackX1: Single;
  Ink, Dim: TDEColor;

  { One button shape for the whole bar, so RUN, STOP, CLEAR and the two page
    tabs cannot drift apart.  A disabled button still draws its frame: the page
    should say what exists, not hide it. }
  procedure Btn(const Br: TDERect; const S: string; AEnabled: Boolean;
    AAccent: TDEColor; AHot: Boolean; ASelected: Boolean);
  var
    F: TDEColor;
    T: TDEColor;
  begin
    if ASelected then
        F := C(0.10, 0.16, 0.21, 1.0)
    else if (not AEnabled) then
        F := C(0.062, 0.075, 0.094, 1.0)
    else if AHot then
        F := C(0.145, 0.175, 0.215, 1.0)
    else
        F := C(0.092, 0.112, 0.140, 1.0);

    if AEnabled then
        Panel(D, Br, F, AAccent, 1)
    else
        Panel(D, Br, F, C(0.22, 0.26, 0.32, 1.0), 1);

    if ASelected then
        T := AAccent
    else if AEnabled then
        T := Ink
    else
        T := C(0.34, 0.38, 0.44, 1.0);
    TextCenter(D, Br, S, 11, T);

    if ASelected then
        D.FillBox(RectV2(Br[0, 0] + 2, Br[1, 1] - 3, Br[1, 0] - 2, Br[1, 1]),
          AAccent);
  end;

begin
  Panel(D, AR, C(0.040, 0.050, 0.066, 1.0), C(0.16, 0.20, 0.26, 1.0), 1);
  D.FillBox(RectV2(AR[0, 0], AR[0, 1], AR[0, 0] + 3, AR[1, 1]), AccentColor);

  L := AR[0, 0];
  R := AR[1, 0];
  T_ := AR[0, 1];
  B := AR[1, 1];
  Mid := (T_ + B) * 0.5;

  if FRunning then
    begin
      Ink := C(0.92, 0.93, 0.96, 1.0);
      Dim := C(0.58, 0.62, 0.70, 1.0);
    end
  else
    begin
      Ink := InkColor;
      Dim := MutedColor;
    end;

  { ---------------------------------- quantiser --------------------------- }
  TextAt(D, L + 18, Mid - 15, 34, 'QP', 10, Dim);
  TextAt(D, L + 44, Mid - 13, 46, IntToStr(FQpValue), 18, Ink);

  FQpMinusRect := RectV2(L + 96, Mid - 15, L + 124, Mid + 15);
  FQpPlusRect := RectV2(L + 130, Mid - 15, L + 158, Mid + 15);
  Btn(FQpMinusRect, '-', (not FRunning) and (FQpValue > QP_MIN), AccentColor,
    FHotButton = 1, False);
  Btn(FQpPlusRect, '+', (not FRunning) and (FQpValue < QP_MAX), AccentColor,
    FHotButton = 2, False);

  { The track is generous on purpose: dragging is the coarse control, the two
    buttons are the fine one, and the ends are printed so neither needs aiming. }
  TrackX0 := L + 172;
  TrackX1 := L + 452;
  FQpRect := RectV2(TrackX0, Mid - 13, TrackX1, Mid + 13);
  D.FillBox(RectV2(TrackX0, Mid - 2, TrackX1, Mid + 2), C(0.20, 0.24, 0.30, 1.0));
  D.FillBox(RectV2(TrackX0, Mid - 2,
    TrackX0 + (TrackX1 - TrackX0) * (FQpValue - QP_MIN) / (QP_MAX - QP_MIN),
    Mid + 2), C(0.20, 0.80, 0.95, 0.75));
  Knob := TrackX0 + (FQpValue - QP_MIN) / (QP_MAX - QP_MIN) * (TrackX1 - TrackX0);
  Knob := Max(TrackX0, Min(TrackX1, Knob));
  D.FillEllipse(RectV2(Knob - 8, Mid - 8, Knob + 8, Mid + 8), AccentColor);
  D.FillEllipse(RectV2(Knob - 3.5, Mid - 3.5, Knob + 3.5, Mid + 3.5),
    C(0.05, 0.07, 0.09, 1.0));
  TextAt(D, TrackX0 - 4, Mid + 11, 40, IntToStr(QP_MIN), 8, Dim);
  TextAt(D, TrackX1 - 22, Mid + 11, 40, IntToStr(QP_MAX), 8, Dim);

  { ----------------------------------- controls --------------------------- }
  FRunRect := RectV2(L + 484, Mid - 15, L + 576, Mid + 15);
  FStopRect := RectV2(L + 584, Mid - 15, L + 676, Mid + 15);
  FResetRect := RectV2(L + 684, Mid - 15, L + 784, Mid + 15);
  Btn(FRunRect, 'RUN', not FRunning, GreenColor, FHotButton = 3, False);
  Btn(FStopRect, 'STOP', FRunning, PinkColor, FHotButton = 4, False);
  Btn(FResetRect, 'CLEAR', (not FRunning) and FPubAny, AmberColor,
    FHotButton = 5, False);

  { ---------------------------------- state line -------------------------- }
  FTabsRect := RectV2(R - 244, Mid - 15, R - 16, Mid + 15);
  if FRunning then
    begin
      TextAt(D, L + 800, Mid - 14, R - 244 - (L + 812), FStage, 11,
        C(0.86, 0.88, 0.93, 1.0));
      D.FillBox(RectV2(L + 800, Mid + 6, R - 258, Mid + 12),
        C(0.14, 0.17, 0.21, 1.0));
      if FStageTotal > 0 then
          D.FillBox(RectV2(L + 800, Mid + 6,
            L + 800 + (R - 258 - (L + 800)) * Min(1.0, FStageNo / FStageTotal),
            Mid + 12), GreenColor);
      TextAt(D, L + 800, Mid + 13, R - 258 - (L + 800),
        Format('%d / %d stages', [FStageNo, FStageTotal]), 8, Dim);
    end
  else
    begin
      if FLoadError <> '' then
          TextAt(D, L + 800, Mid - 15, R - 258 - (L + 800), FLoadError, 10,
            PinkColor)
      else if FStatus <> '' then
          TextAt(D, L + 800, Mid - 15, R - 258 - (L + 800), FStatus, 11,
            C(0.35, 0.93, 0.61, 1.0))
      else
          TextAt(D, L + 800, Mid - 15, R - 258 - (L + 800),
            'space runs   drag or wheel QP   1-6 lane   m metrics   s saves png',
            10, Dim);
      if FPubAny then
          TextAt(D, L + 800, Mid + 4, R - 258 - (L + 800),
            Format('QP %d   %d of %d lanes measured', [FQpValue, Measured_Count,
              LANE_COUNT]), 9, Dim);
    end;

  { --------------------------------- page tabs ---------------------------- }
  FTabLanesRect := RectV2(R - 244, Mid - 15, R - 132, Mid + 15);
  FTabMetricsRect := RectV2(R - 124, Mid - 15, R - 16, Mid + 15);
  Btn(FTabLanesRect, 'LANES', True, AccentColor, FHotButton = 6, FPageIndex = 0);
  Btn(FTabMetricsRect, 'METRICS', True, AccentColor, FHotButton = 7,
    FPageIndex = 1);
end;

procedure TCodecCompareScene.Draw_Strip(D: TDrawEngine; const AR: TDERect);
var
  B0, B1: Int64;
  P0, P1: Double;
begin
  if not FPubAny then
    begin
      StatCard(D, ColumnRect(AR, 0, 3), 'SOURCE', 'not measured yet',
        'press RUN: six lanes, ' + IntToStr(LAB_FRAMES) + ' frames each, QP ' +
        IntToStr(FQpValue), MutedColor);
      StatCard(D, ColumnRect(AR, 1, 3), 'H.264 IPPP   x264 / z264', '-',
        'bytes, time and decoded quality side by side', Lane_Accent(1));
      StatCard(D, ColumnRect(AR, 2, 3), 'H.265 INTRA   x265 / z265', '-',
        'structure matched pairs, measured in yuv420p', Lane_Accent(5));
      Exit;
    end;

  if FRunning then
      StatCard(D, ColumnRect(AR, 0, 3), 'SOURCE',
        Format('%d x %d x %d', [LAB_W, LAB_H, LAB_FRAMES]),
        Format('25 fps, QP %d, %d of %d lanes measured', [FQpValue,
          Measured_Count, LANE_COUNT]), MutedColor)
  else
      StatCard(D, ColumnRect(AR, 0, 3), 'SOURCE',
        Format('%d x %d x %d', [LAB_W, LAB_H, LAB_FRAMES]),
        Format('25 fps, QP %d for every lane, %.1f s for the whole page',
          [FQpValue, FBuildMs / 1000]), MutedColor);

  B0 := FPub[0].Bytes;
  B1 := FPub[1].Bytes;
  P0 := FPub[0].PsnrYuv;
  P1 := FPub[1].PsnrYuv;
  if (B0 > 0) and (B1 > 0) then
      StatCard(D, ColumnRect(AR, 1, 3), 'H.264 IPPP   x264 / z264',
        Ratio_Text(B0, B1),
        Format('z264 %s%% bytes, %s dB YUV',
        [FormatFloat('+0;-0', 100.0 * (B1 - B0) / Max(1, B0)),
         FormatFloat('+0.00;-0.00', P1 - P0)]), Lane_Accent(1))
  else
      StatCard(D, ColumnRect(AR, 1, 3), 'H.264 IPPP   x264 / z264', 'measuring',
        FStage, Lane_Accent(1));

  B0 := FPub[4].Bytes;
  B1 := FPub[5].Bytes;
  P0 := FPub[4].PsnrYuv;
  P1 := FPub[5].PsnrYuv;
  if (B0 > 0) and (B1 > 0) then
      StatCard(D, ColumnRect(AR, 2, 3), 'H.265 INTRA   x265 / z265',
        Ratio_Text(B0, B1),
        Format('z265 %s%% bytes, %s dB YUV',
        [FormatFloat('+0;-0', 100.0 * (B1 - B0) / Max(1, B0)),
         FormatFloat('+0.00;-0.00', P1 - P0)]), Lane_Accent(5))
  else
      StatCard(D, ColumnRect(AR, 2, 3), 'H.265 INTRA   x265 / z265', 'measuring',
        FStage, Lane_Accent(5));
end;

procedure TCodecCompareScene.Draw_Cells(D: TDrawEngine; const AR: TDERect);
var
  I: Integer;
  R: TDERect;
  Pv: TMRaster;
  L: TLaneResult;
  Foot1, Foot2: string;
begin
  for I := 0 to LANE_COUNT - 1 do
    begin
      R := Cell_Rect(AR, I div 2, I mod 2);
      L := FPub[I];
      Pv := nil;
      if (FLab <> nil) and FLab.Ran then
          Pv := FLab.Preview(I);

      if L.Ok then
        begin
          Foot1 := Lane_Foot1(L);
          Foot2 := Lane_Foot2(L);
        end
      else if FRunning then
        begin
          { The lane in flight is the one the stage line names; a tick moving
            along its foot line is enough to say "this one, right now". }
          Foot1 := 'measuring...';
          Foot2 := FStage;
        end
      else
        begin
          Foot1 := '';
          Foot2 := 'press RUN to measure this lane';
        end;

      PictureCell(D, R, FSlots[I], Pv, LANE_TITLE[I], LANE_NOTE[I], Foot1, Foot2,
        Lane_Accent(I));

      { A lane that has just been measured has its numbers but not its decoded
        picture: the lab owns that raster and only hands it over when the whole
        pass is done, so the empty square is explained rather than left bare. }
      if (Pv = nil) and FRunning then
          TextCenter(D, RectV2(R[0, 0] + 12, R[0, 1] + 46, R[1, 0] - 12,
            R[1, 1] - 44), 'decoded preview lands when the run ends', 10,
            MutedColor)
      else if Pv = nil then
          TextCenter(D, RectV2(R[0, 0] + 12, R[0, 1] + 46, R[1, 0] - 12,
            R[1, 1] - 44), 'no preview yet', 10, C(0.30, 0.38, 0.46, 1.0));

      { A QP chip in the corner: after a sweep the page is read against the
        knob that produced it, and the toolbar may already show another one. }
      if L.Ok then
          begin
            D.FillBox(RectV2(R[1, 0] - 66, R[0, 1] + 8, R[1, 0] - 12,
              R[0, 1] + 26), C(0.10, 0.13, 0.17, 1.0));
            TextCenter(D, RectV2(R[1, 0] - 66, R[0, 1] + 8, R[1, 0] - 12,
              R[0, 1] + 26), 'QP ' + IntToStr(FQpValue), 9, Lane_Accent(I));
          end;

      if FRunning and (not L.Ok) then
          D.FillBox(RectV2(R[0, 0] + 12, R[1, 1] - 12,
            R[0, 0] + 12 + (R[1, 0] - R[0, 0] - 24) *
            ((FSpinner mod 60) / 60), R[1, 1] - 9), Lane_Accent(I));

      if I = FSelLane then
        begin
          D.DrawBox(R, Lane_Accent(I), 2);
          D.FillBox(RectV2(R[0, 0], R[1, 1] - 22, R[0, 0] + 3, R[1, 1]),
            Lane_Accent(I));
        end
      else if I = FHotLane then
        begin
          D.DrawBox(R, C(0.55, 0.62, 0.72, 1.0), 1);
          TextAt(D, R[1, 0] - 118, R[0, 1] + 5, 110, 'click to open', 8,
            C(0.72, 0.78, 0.86, 1.0));
        end;
    end;
end;

procedure TCodecCompareScene.Draw_Detail(D: TDrawEngine; const AR: TDERect);
var
  L, P: TLaneResult;
  Partner, I: Integer;
  X, ChipW, W: Single;
  Chips: array [0 .. 5] of string;
  Accent: TDEColor;

  procedure Chip(const AX, AY, AW: Single; const ALabel, AValue: string;
    AColor: TDEColor);
  begin
    TextAt(D, AX, AY, AW, ALabel, 8, MutedColor);
    TextAt(D, AX, AY + 12, AW, AValue, 12, AColor);
  end;

begin
  Accent := Lane_Accent(FSelLane);
  Panel(D, AR, C(0.052, 0.065, 0.084, 1.0), Accent, 1);
  D.FillBox(RectV2(AR[0, 0], AR[0, 1], AR[0, 0] + 4, AR[1, 1]), Accent);

  L := FPub[FSelLane];
  Partner := FSelLane xor 1;
  W := AR[1, 0] - AR[0, 0];

  TextAt(D, AR[0, 0] + 18, AR[0, 1] + 10, 420, LANE_TITLE[FSelLane], 14,
    Accent);
  TextAt(D, AR[0, 0] + 18, AR[0, 1] + 30, 620, LANE_NOTE[FSelLane], 10,
    MutedColor);

  { Six numbers, one row: the same six the METRICS row carries, so opening a
    lane here is not a trip to another page. }
  if L.Ok then
    begin
      Chips[0] := 'BYTES';
      Chips[1] := 'BPP';
      Chips[2] := 'ENCODE';
      Chips[3] := 'FRAMES';
      Chips[4] := 'PSNR Y';
      Chips[5] := 'PSNR YUV';
      X := AR[0, 0] + 18;
      ChipW := 118;
      Chip(X, AR[0, 1] + 52, ChipW, Chips[0], IntToStr(L.Bytes), InkColor);
      Chip(X + ChipW, AR[0, 1] + 52, ChipW, Chips[1],
        FormatFloat('0.0000', L.Bytes * 8 / (LAB_W * LAB_H * LAB_FRAMES)),
        InkColor);
      Chip(X + ChipW * 2, AR[0, 1] + 52, ChipW, Chips[2],
        IntToStr(L.EncodeMs) + ' ms', InkColor);
      Chip(X + ChipW * 3, AR[0, 1] + 52, ChipW, Chips[3],
        Format('%d/%d', [L.Decoded, L.Frames]), InkColor);
      Chip(X + ChipW * 4, AR[0, 1] + 52, ChipW, Chips[4],
        FormatFloat('0.00', L.PsnrY), InkColor);
      Chip(X + ChipW * 5, AR[0, 1] + 52, ChipW, Chips[5],
        FormatFloat('0.00', L.PsnrYuv), Accent);

      { Against its own pair: the page exists to answer this one question. }
      if FPub[Partner].Ok then
        begin
          P := FPub[Partner];
          TextAt(D, AR[1, 0] - 470, AR[0, 1] + 12, 452,
            Format('against %s', [LANE_TITLE[Partner]]), 10, MutedColor);
          TextAt(D, AR[1, 0] - 470, AR[0, 1] + 30, 452,
            Format('%s%% bytes   %s dB YUV',
            [FormatFloat('+0;-0', 100.0 * (L.Bytes - P.Bytes) / Max(1, P.Bytes)),
             FormatFloat('+0.00;-0.00', L.PsnrYuv - P.PsnrYuv)]), 13, InkColor);
          { A bar pair: this lane over its partner, same scale. }
          I := Round(120 * L.Bytes / Max(1, Max(L.Bytes, P.Bytes)));
          D.FillBox(RectV2(AR[1, 0] - 470, AR[0, 1] + 54, AR[1, 0] - 350,
            AR[0, 1] + 62), C(0.14, 0.17, 0.22, 1.0));
          D.FillBox(RectV2(AR[1, 0] - 470, AR[0, 1] + 54, AR[1, 0] - 470 + I,
            AR[0, 1] + 62), Accent);
          I := Round(120 * P.Bytes / Max(1, Max(L.Bytes, P.Bytes)));
          D.FillBox(RectV2(AR[1, 0] - 340, AR[0, 1] + 54, AR[1, 0] - 220,
            AR[0, 1] + 62), C(0.14, 0.17, 0.22, 1.0));
          D.FillBox(RectV2(AR[1, 0] - 340, AR[0, 1] + 54, AR[1, 0] - 340 + I,
            AR[0, 1] + 62), Lane_Accent(Partner));
        end;
    end
  else
      TextAt(D, AR[0, 0] + 18, AR[0, 1] + 52, W - 60,
        'this lane has not reported yet - press RUN, or wait for the run in flight',
        11, MutedColor);

  TextAt(D, AR[1, 0] - 234, AR[1, 1] - 20, 200, 'esc closes this lane', 9,
    MutedColor);
end;

procedure TCodecCompareScene.Draw_Metrics(D: TDrawEngine; const AR: TDERect);
const
  HEAD: array [0 .. 10] of string = ('LANE', 'MODE', 'KNOB', 'BYTES', 'BPP',
    'MS', 'FPS', 'Y dB', 'U dB', 'V dB', 'YUV dB');
var
  I, K: Integer;
  Row: TDERect;
  Cols: array [0 .. 10] of Single;
  L: TLaneResult;
  Base: array [0 .. 10] of Single;
  Total: Single;
begin
  Panel(D, AR, C(0.036, 0.046, 0.060, 1.0), C(0.16, 0.20, 0.26, 1.0), 1);
  { Column edges as fractions of the panel: the numbers decide the widths, so
    nothing is clipped when the window changes size. }
  Base[0] := 0.00; Base[1] := 0.13; Base[2] := 0.21; Base[3] := 0.30;
  Base[4] := 0.44; Base[5] := 0.52; Base[6] := 0.59; Base[7] := 0.66;
  Base[8] := 0.74; Base[9] := 0.81; Base[10] := 0.88;
  Total := AR[1, 0] - AR[0, 0] - 32;
  for K := 0 to 10 do
      Cols[K] := AR[0, 0] + 16 + Total * Base[K];

  Row := RectV2(AR[0, 0], AR[0, 1] + 6, AR[1, 0], AR[0, 1] + 34);
  for K := 0 to 10 do
      TextAt(D, Cols[K], Row[0, 1] + 4, 150, HEAD[K], 9, MutedColor);
  D.DrawLine(Vec2(AR[0, 0] + 14, Row[1, 1] + 2), Vec2(AR[1, 0] - 14, Row[1, 1] + 2),
    C(0.19, 0.23, 0.29, 1.0), 1);

  FRowTop := AR[0, 1] + 40;
  FRowH := Min(52, Max(30, (AR[1, 1] - FRowTop - 44) / LANE_COUNT));
  for I := 0 to LANE_COUNT - 1 do
    begin
      Row := RectV2(AR[0, 0] + 8, FRowTop + I * FRowH, AR[1, 0] - 8,
        FRowTop + I * FRowH + FRowH - 2);
      if I = FSelLane then
        begin
          D.FillBox(Row, C(0.085, 0.105, 0.135, 1.0));
          D.FillBox(RectV2(Row[0, 0], Row[0, 1], Row[0, 0] + 3, Row[1, 1]),
            Lane_Accent(I));
        end
      else if I = FHotLane then
          D.FillBox(Row, C(0.062, 0.076, 0.096, 1.0));
      D.DrawLine(Vec2(Row[0, 0], Row[1, 1]), Vec2(Row[1, 0], Row[1, 1]),
        C(0.10, 0.12, 0.15, 1.0), 1);
      L := FPub[I];
      TextAt(D, Cols[0], Row[0, 1] + 10, 220, LANE_TITLE[I], 11, Lane_Accent(I));
      TextAt(D, Cols[1], Row[0, 1] + 10, 130, L.Mode, 10, InkColor);
      TextAt(D, Cols[2], Row[0, 1] + 10, 96, L.Knob, 10, MutedColor);
      if L.Ok then
        begin
          TextAt(D, Cols[3], Row[0, 1] + 10, 130, IntToStr(L.Bytes), 10, InkColor);
          TextAt(D, Cols[4], Row[0, 1] + 10, 90,
            FormatFloat('0.0000', L.Bytes * 8 / (LAB_W * LAB_H * LAB_FRAMES)), 10,
            InkColor);
          TextAt(D, Cols[5], Row[0, 1] + 10, 90, IntToStr(L.EncodeMs), 10, InkColor);
          TextAt(D, Cols[6], Row[0, 1] + 10, 90,
            FormatFloat('0.0', LAB_FRAMES * 1000 / Max(1, L.EncodeMs)), 10, InkColor);
          TextAt(D, Cols[7], Row[0, 1] + 10, 76, FormatFloat('0.00', L.PsnrY), 10,
            InkColor);
          TextAt(D, Cols[8], Row[0, 1] + 10, 76, FormatFloat('0.00', L.PsnrU), 10,
            MutedColor);
          TextAt(D, Cols[9], Row[0, 1] + 10, 76, FormatFloat('0.00', L.PsnrV), 10,
            MutedColor);
          TextAt(D, Cols[10], Row[0, 1] + 10, 90, FormatFloat('0.00', L.PsnrYuv),
            11, Lane_Accent(I));
        end
      else
          TextAt(D, Cols[3], Row[0, 1] + 10, 520,
            IfThen(FRunning, FStage, 'not measured'), 10, MutedColor);
    end;

  if FLab <> nil then
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 26, Total,
        'every PSNR is measured in yuv420p against one shared 4:2:0 source; the ' +
        'two RGB to YUV front ends agree to ' +
        FormatFloat('0.00', FLab.FrontEndPsnr) + ' dB', 9, MutedColor)
  else
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 26, Total,
        'press RUN: the table fills lane by lane while the encoders work', 9,
        MutedColor);
  TextAt(D, AR[1, 0] - 300, AR[1, 1] - 26, 280,
    'click a row to open it   l lanes', 9, MutedColor);

  { Whatever height is left goes to the one thing a table cannot show at a
    glance: rate against quality.  Six dots, one per lane, on shared axes. }
  Draw_Rd(D, RectV2(AR[0, 0] + 16, FRowTop + LANE_COUNT * FRowH + 12,
    AR[1, 0] - 16, AR[1, 1] - 36));
end;

{ Rate against distortion for the six lanes: bits per pixel across, PSNR YUV
  up.  Drawn only when the panel has room for it, so a short window keeps a
  readable table instead of a squeezed chart. }
procedure TCodecCompareScene.Draw_Rd(D: TDrawEngine; const AR: TDERect);
var
  I, J, K: Integer;
  L: TLaneResult;
  Bpp: array [0 .. LANE_COUNT - 1] of Double;
  XMin, XMax, YMin, YMax, X, Y, R: Double;
  PX, PY: array [0 .. LANE_COUNT - 1] of Single;
  Order: array [0 .. LANE_COUNT - 1] of Integer;
  Ly: Single;
  Plot: TDERect;
begin
  if (AR[1, 1] - AR[0, 1]) < 96 then
      Exit;
  XMax := 0;
  YMin := 1E9;
  YMax := -1E9;
  for I := 0 to LANE_COUNT - 1 do
    begin
      L := FPub[I];
      Bpp[I] := 0;
      if L.Ok then
        begin
          Bpp[I] := L.Bytes * 8 / (LAB_W * LAB_H * LAB_FRAMES);
          if Bpp[I] > XMax then
              XMax := Bpp[I];
          if L.PsnrYuv < YMin then
              YMin := L.PsnrYuv;
          if L.PsnrYuv > YMax then
              YMax := L.PsnrYuv;
        end;
    end;
  TextAt(D, AR[0, 0], AR[0, 1], 460, 'rate against quality  /  QP ' +
    IntToStr(FQpValue), 11, InkColor);
  TextAt(D, AR[1, 0] - 320, AR[0, 1] + 1, 300,
    'bpp across, PSNR YUV up', 9, MutedColor);
  Plot := RectV2(AR[0, 0] + 58, AR[0, 1] + 26, AR[1, 0] - 184, AR[1, 1] - 16);
  if XMax <= 0 then
    begin
      TextCenter(D, Plot, 'no measurement yet', 10, MutedColor);
      Exit;
    end;
  if YMax - YMin < 2 then
    begin
      YMin := YMin - 1;
      YMax := YMax + 1;
    end;
  YMin := Floor(YMin);
  YMax := Ceil(YMax);

  { Grid and axis labels: three horizontal rules are enough to read a value,
    and the numbers carry the rest. }
  for J := 0 to 3 do
    begin
      Y := YMin + (YMax - YMin) * J / 3;
      PY[J] := Plot[1, 1] - (Plot[1, 1] - Plot[0, 1]) * (Y - YMin) / (YMax - YMin);
      D.DrawLine(Vec2(Plot[0, 0], PY[J]), Vec2(Plot[1, 0], PY[J]),
        C(0.13, 0.16, 0.20, 1.0), 1);
      TextAt(D, AR[0, 0], PY[J] - 7, 52, FormatFloat('0.0', Y), 9, MutedColor);
    end;
  D.DrawLine(Vec2(Plot[0, 0], Plot[1, 1]), Vec2(Plot[1, 0], Plot[1, 1]),
    C(0.24, 0.28, 0.34, 1.0), 1);
  for J := 0 to 2 do
    begin
      X := XMax * J / 2;
      PX[J] := Plot[0, 0] + (Plot[1, 0] - Plot[0, 0]) * X / XMax;
      TextAt(D, PX[J] - 24, Plot[1, 1] + 4, 60, FormatFloat('0.0', X), 9,
        MutedColor);
    end;

  for I := 0 to LANE_COUNT - 1 do
    begin
      L := FPub[I];
      if not L.Ok then
          Continue;
      PX[I] := Plot[0, 0] + (Plot[1, 0] - Plot[0, 0]) * Bpp[I] / XMax;
      PY[I] := Plot[1, 1] - (Plot[1, 1] - Plot[0, 1]) * (L.PsnrYuv - YMin) /
        (YMax - YMin);
      if I = FSelLane then
          R := 8
      else if I = FHotLane then
          R := 6.5
      else
          R := 5;
      D.FillEllipse(RectV2(PX[I] - R, PY[I] - R, PX[I] + R, PY[I] + R),
        Lane_Accent(I));
      if (I = FSelLane) or (I = FHotLane) then
          D.DrawEllipse(RectV2(PX[I] - R - 4, PY[I] - R - 4, PX[I] + R + 4,
            PY[I] + R + 4), InkColor, 1);
    end;

  { Names sit in one column to the right.  Two lanes can share a quality and a
    rate closely enough for their labels to land on top of each other, so the
    column is laid out top down with a fixed line pitch instead of at the dot. }
  for I := 0 to LANE_COUNT - 1 do
      Order[I] := I;
  for I := 0 to LANE_COUNT - 2 do
    for J := I + 1 to LANE_COUNT - 1 do
      if (not FPub[Order[I]].Ok) or
        (FPub[Order[J]].Ok and (PY[Order[J]] < PY[Order[I]])) then
        begin
          K := Order[I];
          Order[I] := Order[J];
          Order[J] := K;
        end;
  Ly := 0;
  for I := 0 to LANE_COUNT - 1 do
    begin
      K := Order[I];
      if not FPub[K].Ok then
          Continue;
      if PY[K] - 7 > Ly then
          Ly := PY[K] - 7;
      TextAt(D, Plot[1, 0] + 12, Ly, 170, LANE_TITLE[K], 9, Lane_Accent(K));
      Ly := Ly + 13;
    end;
end;

{ ------------------------------ the input path ---------------------------- }

function TCodecCompareScene.Work_Path(const AName: string): string;
begin
  { <exe>_<name> in the work directory.  A caller never passes a path, only a
    suffix, so no file this demo writes can land outside that directory. }
  Result := IncludeTrailingPathDelimiter(FWorkDir) + FFilePrefix + '_' + AName;
end;

function TCodecCompareScene.Take_Save_Request: Boolean;
begin
  Result := FWantSave;
  FWantSave := False;
end;

procedure TCodecCompareScene.Set_Status(const AText: string);
begin
  FStatus := AText;
end;

function TCodecCompareScene.Snapshot: string;
begin
  Result := Format('page=%d sel=%d hot=%d btn=%d qp=%d run=%d lanes=%d/%d',
    [FPageIndex, FSelLane, FHotLane, FHotButton, FQpValue, Ord(FRunning),
     Measured_Count, LANE_COUNT]);
end;

function TCodecCompareScene.Measured_Count: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to LANE_COUNT - 1 do
    begin
      if FPub[I].Ok then
          Inc(Result);
    end;
end;

function TCodecCompareScene.Mouse_Move(const X, Y: Single): Boolean;
var
  I, Hot, HotBtn: Integer;
  R: TDERect;

  function Inside(const Q: TDERect): Boolean;
  begin
    Result := (X >= Q[0, 0]) and (X <= Q[1, 0]) and (Y >= Q[0, 1]) and
      (Y <= Q[1, 1]);
  end;

begin
  Result := False;

  { The toolbar answers first: it sits above everything and its buttons are the
    only targets that live on the same row as the page tabs. }
  HotBtn := 0;
  if Inside(FQpMinusRect) then
      HotBtn := 1
  else if Inside(FQpPlusRect) then
      HotBtn := 2
  else if Inside(FRunRect) then
      HotBtn := 3
  else if Inside(FStopRect) then
      HotBtn := 4
  else if Inside(FResetRect) then
      HotBtn := 5
  else if Inside(FTabLanesRect) then
      HotBtn := 6
  else if Inside(FTabMetricsRect) then
      HotBtn := 7;
  if HotBtn <> FHotButton then
    begin
      FHotButton := HotBtn;
      Result := True;
    end;

  Hot := -1;
  if FPageIndex = 0 then
    begin
      for I := 0 to LANE_COUNT - 1 do
        begin
          R := Cell_Rect(FCellArea, I div 2, I mod 2);
          if (X >= R[0, 0]) and (X <= R[1, 0]) and (Y >= R[0, 1]) and
            (Y <= R[1, 1]) then
              Hot := I;
        end;
    end
  else
    begin
      for I := 0 to LANE_COUNT - 1 do
        begin
          R := RectV2(FCellArea[0, 0] + 8, FRowTop + I * FRowH,
            FCellArea[1, 0] - 8, FRowTop + I * FRowH + FRowH - 2);
          if (X >= R[0, 0]) and (X <= R[1, 0]) and (Y >= R[0, 1]) and
            (Y <= R[1, 1]) then
              Hot := I;
        end;
    end;
  if Hot <> FHotLane then
    begin
      FHotLane := Hot;
      Result := True;
    end;

  { Dragging the quantiser: the knob follows the pointer until the button is
    released, even when the pointer leaves the track. }
  if FQpDrag then
    begin
      FQpValue := Round(QP_MIN + (X - FQpRect[0, 0]) / Max(1.0, FQpRect[1, 0] -
        FQpRect[0, 0]) * (QP_MAX - QP_MIN));
      FQpValue := Max(QP_MIN, Min(QP_MAX, FQpValue));
      Result := True;
    end;
end;

function TCodecCompareScene.Mouse_Down(const X, Y: Single): Boolean;
var
  I: Integer;
  R: TDERect;

  function Inside(const Q: TDERect): Boolean;
  begin
    Result := (X >= Q[0, 0]) and (X <= Q[1, 0]) and (Y >= Q[0, 1]) and
      (Y <= Q[1, 1]);
  end;

begin
  Result := True;

  { ------------------------------------ toolbar --------------------------- }
  if Inside(FQpMinusRect) then
    begin
      if not FRunning then
          FQpValue := Max(QP_MIN, FQpValue - 1);
      Exit;
    end;
  if Inside(FQpPlusRect) then
    begin
      if not FRunning then
          FQpValue := Min(QP_MAX, FQpValue + 1);
      Exit;
    end;
  if Inside(RectV2(FQpRect[0, 0] - 10, FQpRect[0, 1], FQpRect[1, 0] + 10,
    FQpRect[1, 1])) then
    begin
      if not FRunning then
        begin
          FQpDrag := True;
          Mouse_Move(X, Y);
        end;
      Exit;
    end;
  if Inside(FRunRect) then
    begin
      if not FRunning then
          Start_Run;
      Exit;
    end;
  if Inside(FStopRect) then
    begin
      Stop_Run;
      Exit;
    end;
  if Inside(FResetRect) then
    begin
      if not FRunning then
        begin
          if FLab <> nil then
              FreeAndNil(FLab);
          Clear_Publication;
          FStatus := '';
          FBuildMs := 0;
          FSelLane := -1;
          for I := 0 to LANE_COUNT - 1 do
              FSlots[I].Invalidate;
        end;
      Exit;
    end;
  if Inside(FTabLanesRect) then
    begin
      FPageIndex := 0;
      Exit;
    end;
  if Inside(FTabMetricsRect) then
    begin
      FPageIndex := 1;
      Exit;
    end;

  { --------------------------------------- page --------------------------- }
  if FPageIndex = 0 then
    begin
      for I := 0 to LANE_COUNT - 1 do
        begin
          R := Cell_Rect(FCellArea, I div 2, I mod 2);
          if (X >= R[0, 0]) and (X <= R[1, 0]) and (Y >= R[0, 1]) and
            (Y <= R[1, 1]) then
            begin
              if FSelLane = I then
                  FSelLane := -1
              else
                  FSelLane := I;
              Exit;
            end;
        end;
    end
  else
    begin
      for I := 0 to LANE_COUNT - 1 do
        begin
          R := RectV2(FCellArea[0, 0] + 8, FRowTop + I * FRowH,
            FCellArea[1, 0] - 8, FRowTop + I * FRowH + FRowH - 2);
          if (X >= R[0, 0]) and (X <= R[1, 0]) and (Y >= R[0, 1]) and
            (Y <= R[1, 1]) then
            begin
              if FSelLane = I then
                  FSelLane := -1
              else
                  FSelLane := I;
              Exit;
            end;
        end;
    end;
  Result := False;
end;

function TCodecCompareScene.Mouse_Up(const X, Y: Single): Boolean;
begin
  Result := FQpDrag;
  FQpDrag := False;
end;

function TCodecCompareScene.Mouse_Wheel(const ADelta: Integer): Boolean;
begin
  Result := False;
  if FRunning or (ADelta = 0) then
      Exit;
  if ADelta > 0 then
      FQpValue := Max(QP_MIN, FQpValue - 1)
  else
      FQpValue := Min(QP_MAX, FQpValue + 1);
  Result := True;
end;

function TCodecCompareScene.Key_Down(var AKey: Word): Boolean;
begin
  Result := True;
  case AKey of
    vkSpace:
      if not FRunning then
          Start_Run;
    vkEscape:
      if FRunning then
          Stop_Run
      else
          FSelLane := -1;
    Ord('1') .. Ord('6'):
      FSelLane := AKey - Ord('1');
    Ord('M'):
      FPageIndex := 1;
    Ord('L'):
      FPageIndex := 0;
    Ord('T'):
      FPageIndex := 1 - FPageIndex;
    Ord('S'):
      FWantSave := True;
    Ord('C'):
      begin
        if not FRunning then
          begin
            if FLab <> nil then
                FreeAndNil(FLab);
            Clear_Publication;
            FStatus := '';
            FBuildMs := 0;
            FSelLane := -1;
          end;
      end;
    vkLeft, vkMinus:
      if not FRunning then
          FQpValue := Max(QP_MIN, FQpValue - 1);
    vkRight:
      if not FRunning then
          FQpValue := Min(QP_MAX, FQpValue + 1);
    vkPrior:
      if not FRunning then
          FQpValue := Max(QP_MIN, FQpValue - 5);
    vkNext:
      if not FRunning then
          FQpValue := Min(QP_MAX, FQpValue + 5);
  else
    Result := False;
  end;
end;

procedure TCodecCompareScene.Report(const ALog: TStrings);
var
  I: Integer;
  L: TLaneResult;
  Ok: Boolean;
begin
  inherited Report(ALog);
  ALog.Add(Format('cc:work_dir=%s', [FWorkDir]));
  ALog.Add(Format('cc:build_ms=%d', [FBuildMs]));
  if FLoadError <> '' then
      ALog.Add('cc:error=' + FLoadError);
  if FLab = nil then
    begin
      ALog.Add('cc:state=FAILED no lab');
      Exit;
    end;

  ALog.Add(Format('cc:front_end_agreement_psnr=%.2f', [FLab.FrontEndPsnr]));
  { Lanes 0, 2 and 4 are the FFmpeg ones: their PSNR carries the front end
    difference, so the corrected column is what should be compared with the
    Pascal lanes.  Both numbers are printed, never just the flattering one. }
  for I := 0 to LANE_COUNT - 1 do
    begin
      L := FLab.Lane(I);
      if (I in [0, 2, 4]) and L.Ok then
          ALog.Add(Format('cc:front_end_corrected lane=%d measured=%.2f corrected=%.2f',
            [I, L.PsnrYuv, Corrected_Psnr(L.PsnrYuv, FLab.FrontEndPsnr)]));
    end;
  Ok := True;
  for I := 0 to LANE_COUNT - 1 do
    begin
      L := FLab.Lane(I);
      ALog.Add(Format('cc:lane=%d id=%s bytes=%d ms=%d frames=%d/%d psnr_yuv=%.2f psnr_y=%.2f recon_maxdiff=%d ok=%s%s',
        [I, L.Id, L.Bytes, L.EncodeMs, L.Decoded, L.Frames, L.PsnrYuv, L.PsnrY,
         L.ReconMaxDiff, BoolToStr(L.Ok, True),
         IfThen(L.Detail <> '', ' detail=' + L.Detail, '')]));
      if not L.Ok then
          Ok := False;
    end;

  { A positive gap between the swapped and the nominal chroma pairing would
    mean the planes are crossed somewhere, and every PSNR here would be a
    measurement of the wrong thing. }
  for I := 0 to LANE_COUNT - 1 do
    begin
      L := FLab.Lane(I);
      if L.Ok and (L.PsnrYuvSwap > L.PsnrYuv + 0.01) then
        begin
          ALog.Add(Format('cc:check_chroma_order=FAIL lane=%d nominal=%.2f swapped=%.2f',
            [I, L.PsnrYuv, L.PsnrYuvSwap]));
          Ok := False;
        end;
    end;
  if Ok then
      ALog.Add('cc:check_chroma_order=ok');

  { The H.265 encoder codes IDR with deblocking disabled, so its own
    reconstruction must equal what a decoder makes of its bitstream.  A
    non-zero value here is a bitstream bug, not a quality issue. }
  L := FLab.Lane(5);
  if L.Ok and (L.ReconMaxDiff >= 0) then
    begin
      if L.ReconMaxDiff = 0 then
          ALog.Add('cc:check_265_recon_matches_stream=ok')
      else
        begin
          ALog.Add(Format('cc:check_265_recon_matches_stream=FAIL maxdiff=%d',
            [L.ReconMaxDiff]));
          Ok := False;
        end;
    end;

  if Ok then
      ALog.Add('cc:state=ok')
  else
      ALog.Add('cc:state=FAILED');
end;

{ -------------------------------- the form -------------------------------- }

function T_900_FFmpegVsPascalCodecForm.Save_View(const APath: string): Boolean;
var
  Bmp: TBitmap;
  Intf: TDrawEngineInterface_FMX;
  Eng: TDrawEngine;
  Ctx: TDemoContext;
  W, H: Integer;
begin
  Result := False;
  W := Round(pbScene.Width);
  H := Round(pbScene.Height);
  if (W <= 0) or (H <= 0) then
      Exit;
  Bmp := TBitmap.Create;
  Intf := TDrawEngineInterface_FMX.Create;
  Eng := TDrawEngine.Create;
  try
    Bmp.SetSize(W, H);
    Bmp.Canvas.Font.Family := 'Segoe UI';
    Bmp.Canvas.Font.Size := 14;
    Intf.SetSurface(Bmp.Canvas, Bmp);
    Eng.DrawInterface := Intf;
    Eng.SetSize;
    Eng.ViewOptions := [];
    Ctx.Width := W;
    Ctx.Height := H;
    Ctx.Time := 0;
    Ctx.SceneIndex := 0;
    Ctx.SceneCount := 1;
    Ctx.LiveActive := True;
    Ctx.LiveParam[0] := 0;
    Ctx.LiveParam[1] := 0;
    Ctx.LiveParam[2] := 0;
    Eng.FillBox(RectV2(-2, -2, W + 2, H + 2), BgColor);
    FScene.Render(Eng, Ctx);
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

procedure T_900_FFmpegVsPascalCodecForm.Log_Ui(const AText: string);
var
  I: Integer;
begin
  if FLog = nil then
      Exit;
  FLog.Add(Format('%s %s | %s', [FormatDateTime('hh:nn:ss.zzz', Now), AText,
    FScene.Snapshot]));
  if FLog.Count > 400 then
    begin
      for I := 0 to 199 do
          FLog.Delete(0);
    end;
  FLog.SaveToFile(FScene.Work_Path('ui.log'));
end;

procedure T_900_FFmpegVsPascalCodecForm.FormCreate(Sender: TObject);
begin
  FScene := TCodecCompareScene.Create;
  FHost := TMotionDemoHost.Create(Self, pbScene, FScene);
  FHost.ParseCommandLine;
  { A capture has nobody to press RUN, so only the unattended paths measure on
    their own.  The live window waits to be asked. }
  FScene.Set_Auto(FHost.UsesAutomation);

  { The trace is off unless asked for: a demo that writes a log by default is
    a demo that litters the work directory. }
  if Pos('--ui-log', LowerCase(ParamStr(0) + ' ' + ParamStr(1) + ' ' +
    ParamStr(2))) > 0 then
    begin
      FLog := TStringList.Create;
      Log_Ui('start');
    end;
end;

procedure T_900_FFmpegVsPascalCodecForm.FormShow(Sender: TObject);
begin
  { Encoder work runs inside the first paint; a live timer would only repaint
    the same finished experiment. }
  if FHost.UsesAutomation then
    begin
      Timer1.Enabled := False;
      Exit;
    end;
  Timer1.Interval := 60;
  Timer1.Enabled := True;
end;

procedure T_900_FFmpegVsPascalCodecForm.FormDestroy(Sender: TObject);
begin
  FHost.Free;
  FScene.Free;
end;

procedure T_900_FFmpegVsPascalCodecForm.pbScenePaint(Sender: TObject;
  Canvas: TCanvas);
begin
  FHost.PaintLive;
end;

procedure T_900_FFmpegVsPascalCodecForm.pbSceneMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Single);
begin
  if FScene = nil then
      Exit;
  if FScene.Mouse_Move(X, Y) then
    begin
      Log_Ui(Format('move %.0f,%.0f', [X, Y]));
      pbScene.Repaint;
    end;
end;

procedure T_900_FFmpegVsPascalCodecForm.pbSceneMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if FScene = nil then
      Exit;
  if Button = TMouseButton.mbLeft then
    begin
      Log_Ui(Format('down %.0f,%.0f', [X, Y]));
      if FScene.Mouse_Down(X, Y) then
          pbScene.Repaint;
    end;
end;

procedure T_900_FFmpegVsPascalCodecForm.pbSceneMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if FScene = nil then
      Exit;
  Log_Ui(Format('up %.0f,%.0f', [X, Y]));
  if FScene.Mouse_Up(X, Y) then
      pbScene.Repaint;
end;

procedure T_900_FFmpegVsPascalCodecForm.FormKeyDown(Sender: TObject;
  var Key: Word; var KeyChar: Char; Shift: TShiftState);
var
  K: Word;
  Now_: Cardinal;
begin
  if FScene = nil then
      Exit;
  { A key can arrive twice: as a virtual key and as the character it produced,
    and which of the two FMX delivers depends on how the window was activated.
    Both are accepted, and the character copy is dropped when it merely repeats
    the virtual key that has just been handled. }
  Now_ := TThread.GetTickCount;
  if Key <> 0 then
    begin
      FLastKey := Key;
      FLastKeyTick := Now_;
      K := Key;
    end
  else
    begin
      K := Ord(UpCase(KeyChar));
      if (K = 0) or ((K = FLastKey) and (Now_ - FLastKeyTick < 150)) then
          Exit;
      FLastKey := K;
      FLastKeyTick := Now_;
    end;
  Log_Ui(Format('key %d', [K]));
  if FScene.Key_Down(K) then
      Key := 0;
  { S asks for a file rather than a repaint: the page as it stands, written by
    the renderer that drew it. }
  if FScene.Take_Save_Request then
    begin
      try
        if Save_View(FScene.Work_Path('screen.png')) then
            FScene.Set_Status('saved ' + ExtractFileName(FScene.Work_Path('screen.png')))
        else
            FScene.Set_Status('could not write screen.png');
      except
        on E: Exception do
            FScene.Set_Status('save failed: ' + E.ClassName);
      end;
      Log_Ui('save ' + FScene.Snapshot);
    end;
  pbScene.Repaint;
end;

procedure T_900_FFmpegVsPascalCodecForm.pbSceneMouseWheel(Sender: TObject;
  Shift: TShiftState; WheelDelta: Integer; var Handled: Boolean);
begin
  Handled := True;
  if FScene = nil then
      Exit;
  Log_Ui(Format('wheel %d', [WheelDelta]));
  if FScene.Mouse_Wheel(WheelDelta) then
      pbScene.Repaint;
end;

procedure T_900_FFmpegVsPascalCodecForm.Timer1Timer(Sender: TObject);
begin
  FHost.Advance;
  { A run in flight needs a clock of its own: the stage line, the progress bar
    and the spinner all have to move while the encoders are busy. }
  if FScene <> nil then
    begin
      FScene.Tick;
      { The run reports itself into the log once per change, so a session can be
        read back afterwards without a debugger. }
      if FScene.Trace_Text <> FLastTrace then
        begin
          FLastTrace := FScene.Trace_Text;
          Log_Ui('watch ' + FLastTrace);
        end;
    end;
  pbScene.Repaint;
end;

function T_900_FFmpegVsPascalCodecForm.RunAutomation: Boolean;
begin
  Result := FHost.RunAutomation;
end;

function T_900_FFmpegVsPascalCodecForm.GetExitCode: Integer;
begin
  if FHost <> nil then
      Result := FHost.ExitCode
  else
      Result := 1;
end;

end.
