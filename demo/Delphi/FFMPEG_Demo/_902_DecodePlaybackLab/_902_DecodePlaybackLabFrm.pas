unit _902_DecodePlaybackLabFrm;

{
  DECODE PLAYBACK LAB - the page (demo 902)
  =========================================

  WHAT THIS PAGE IS
  -----------------
  A player for the frames a decoder actually produced, not a contact sheet of
  statistics.  Four lanes are encoded and decoded in the background; as each
  lane lands its 60 pictures are handed to the page and the page starts playing
  them at 25 fps while the remaining encoders are still working.

  WHAT CAN BE DONE WITH IT
  ------------------------
    play / pause        space, or the play button, or a click on the picture
    step                left / right, or the two step buttons, or the wheel
    seek                drag anywhere on the quality strip
    pick lanes          click a lane card for A; its B chip picks the lane B
    compare             A, BLINK, SPLIT (draggable divider), DIFF, ERR
    speed               0.25x / 0.5x / 1x / 2x
    save                s writes lab_view.png through the renderer itself

  WHY THE QUALITY STRIP IS THE TIMELINE
  ------------------------------------
  Each frame's PSNR is measured while decoding, so the scrub bar can be a
  quality track: every bar is one frame, its height is that frame's YUV PSNR,
  and the key pictures of lane A are marked underneath.  Scrubbing then reads
  as "where does this stream get worse", which is the question a single average
  cannot answer - an I frame is cheap and good, a P frame after a scene change
  is neither.

  WHAT THE PAGE REFUSES TO GUESS
  ------------------------------
  A lane that fails to decode is not drawn as if it were empty: the card says
  what failed, and the viewer names the lane that is missing.  A frame index
  past the decoded count is clamped rather than read out of bounds.

  THREADING
  ---------
  The lab is built, run and freed on the worker thread.  Every lane is handed
  over inside TThread.Synchronize, so the copy into the page's own rasters
  happens while the worker is parked and the two threads never touch the same
  picture.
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
  _902_MotionDemo.Chrome,
  _902_MotionDemo.Host,
  _902_DecodePlayback.Lanes;

const
  { Source sizes the lab can be asked for.  The same pictures, more of them:
    320 x 240 is the series' reference, the other two are the capacity test.
    Declared before the class because the scene keeps their rects. }
  SIZE_COUNT = 3;
  SIZE_W: array [0 .. SIZE_COUNT - 1] of Integer = (320, 400, 480);
  SIZE_H: array [0 .. SIZE_COUNT - 1] of Integer = (240, 300, 360);

type
  TPlayScene = class;

  { Builds, runs and frees the lab.  Nothing the painter reads is written by
    this thread directly: stages and finished lanes are relayed through
    Synchronize, and the lab itself dies with the thread. }
  TPlayWorker = class(TThread)
  private
    FScene: TPlayScene;
    FLabRef: TPlayLab;
    FErr: string;
    FWantW: Integer;
    FWantH: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(const AScene: TPlayScene);
    function Cancel_Requested: Boolean;
    procedure Stage_Relay(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Relay(const AIndex: Integer; ALab: TPlayLab);
  end;

  TPlayScene = class(TDemoScene)
  private
    FWorkDir: string;
    { <exe> prefix of every file the page writes; see Work_Path. }
    FFilePrefix: string;
    FBuildMs: Int64;
    FLoadError: string;
    FStatus: string;
    FStage: string;
    FStageNo, FStageTotal: Integer;
    FTraceText: string;
    FQpValue: Integer;
    FAutoMode: Boolean;
    FWantSave: Boolean;
    { The size the next run should use, and the size the pictures in memory
      actually are (they are only equal once a run has landed). }
    FWantW, FWantH: Integer;
    FSourceW, FSourceH: Integer;
    sizes_ready: Boolean;

    FWorker: TPlayWorker;
    FRunning: Boolean;

    { Published by the worker, one lane at a time.  A lane is ready only when
      its pictures are on this side of the thread boundary. }
    FLanes: array [0 .. PB_LANES - 1] of TPlayLane;
    FReady: array [0 .. PB_LANES - 1] of Boolean;
    FDec: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of TMRaster;
    FPn: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of Double;
    FSrc: array [0 .. PB_FRAMES - 1] of TMRaster;
    FSrcBuilt: Boolean;

    { Playhead and view state. }
    FA, FB, FC: Integer;
    FMode: Integer;
    FPos: Double;
    FPlaying: Boolean;
    FSpeed: Double;
    FLoop: Boolean;
    FSplit: Single;
    { Second divider, used by the three way view only. }
    FSplit2: Single;
    FTour: Boolean;
    FTourMs: Single;
    FLastMs: Int64;
    FBlinkMs: Int64;

    { Bitmap caches: one per picture the page can show at once.  C exists only
      for the three way view; the other modes never touch it. }
    FPicA, FPicB, FPicC, FPicS, FPicD: TBitmap;
    FKeyA, FKeyB, FKeyC, FKeyS, FKeyD: Integer;
    FDiff: TMRaster;
    FDiffKey: Integer;

    { Geometry, laid out by the painter and hit tested by the mouse. }
    FBody, FViewRect, FTimeRect, FTrackRect, FRailRect, FStatRect, FPicRect: TDERect;
    FRunRect, FStopRect, FPrevRect, FPlayRect, FNextRect, FLoopRect: TDERect;
    FSpeedRect: array [0 .. 3] of TDERect;
    FModeRect: array [0 .. 5] of TDERect;
    FTourRect: TDERect;
    FSizeRect: array [0 .. SIZE_COUNT - 1] of TDERect;
    FLaneRect, FChipARect, FChipBRect,
      FChipCRect: array [0 .. PB_LANES - 1] of TDERect;
    FHotBtn, FHotLane: Integer;
    { Which divider the pointer is holding: 0 none, 1 the first, 2 the second. }
    FDivDrag: Integer;
    FTimeDrag: Boolean;
    FNowCounter: Integer;
    { Last byte-row layout, kept so Report can state what was drawn. }
    FByteRowH: Single;
    FByteBMax, FByteBLo: Int64;
    FByteBDec: Double;

    function Lane_Note(const AIndex: Integer): string;
    function Lane_Foot(const AIndex: Integer): string;
    function Ready_Count: Integer;
    function Frame_Index: Integer;
    { Seat 0/1/2 is the lane currently sitting in A/B/C; the timeline asks for
      them by seat so the byte row follows the desks, not the lane numbers. }
    function Seat_Lane(const ASeat: Integer): Integer;
    function Seat_Ready(const ASeat: Integer): Boolean;
    function Byte_Heights(const AFrame: Integer): string;
    function Bpp_Text(const AL: TPlayLane): string;
    procedure Ensure_Source;
    procedure Bind_Picture(var ABitmap: TBitmap; var AKey: Integer;
      ARaster: TMRaster; const AKeyNow: Integer);
    function Diff_Raster(const AMode: Integer): TMRaster;
    function Frame_Psnr_At(const AIndex, AFrame: Integer): Double;

    procedure Draw_Toolbar(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Rail(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Viewer(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Timeline(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Stats(D: TDrawEngine; const AR: TDERect);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Report(const ALog: TStrings); override;

    procedure Set_Auto(const AValue: Boolean);
    procedure Start_Run;
    procedure Stop_Run;
    procedure Tick;
    procedure Play_Pause;
    procedure Step_Frame(const ADelta: Integer);
    procedure Seek(const AFrame: Double);
    procedure Set_Mode(const AValue: Integer);
    procedure Cycle_Mode;
    procedure Set_Speed(const AValue: Double);
    procedure Set_Size(const AW, AH: Integer);
    function Mouse_Move(const X, Y: Single): Boolean;
    function Mouse_Down(const X, Y: Single): Boolean;
    function Mouse_Up(const X, Y: Single): Boolean;
    function Mouse_Wheel(const ADelta: Integer): Boolean;
    function Key_Down(var AKey: Word): Boolean;

    function Snapshot: string;
    property Trace_Text: string read FTraceText;
    property Playing: Boolean read FPlaying;
    property Running: Boolean read FRunning;
    function Take_Save_Request: Boolean;
    function Work_Path(const AName: string): string;
    procedure Set_Status(const AText: string);

    { Called from the worker through Synchronize. }
    procedure Stage_Notice(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Ready(const AIndex: Integer; ALab: TPlayLab);
    procedure Lane_Direct(const AIndex: Integer; ALab: TPlayLab);
    procedure Run_Done(const AMs: Int64; const AErr: string);

    { The unattended path: measure on this thread, then let the report and the
      still be produced from real numbers instead of a blank page. }
    procedure Run_Blocking;
  end;

  T_902_DecodePlaybackLabForm = class(TForm)
    pbScene: TPaintBox;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure pbScenePaint(Sender: TObject; Canvas: TCanvas);
    procedure Timer1Timer(Sender: TObject);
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
    FScene: TPlayScene;
    FHost: TMotionDemoHost;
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
  _902_DecodePlaybackLabForm: T_902_DecodePlaybackLabForm;

implementation

{$R *.fmx}

const
  TOOL_H = 56;
  RAIL_W = 292;
  STAT_W = 392;
  TIME_H = 70;

  { Mode ids, in the order the chips are drawn. }
  MODE_A = 0;
  MODE_BLINK = 1;
  MODE_SPLIT = 2;
  MODE_DIFF = 3;
  MODE_ERR = 4;
  { Three lanes, two dividers: the answer to "which of these three is the one
    that looks worse" without clicking back and forth. }
  MODE_TRI = 5;

  MODE_NAME: array [0 .. 5] of string = ('A', 'BLINK', 'SPLIT', 'DIFF', 'ERR',
    'TRI');

  SPEEDS: array [0 .. 3] of Double = (0.25, 0.5, 1.0, 2.0);
  SPEED_NAME: array [0 .. 3] of string = ('0.25x', '0.5x', '1x', '2x');

function Lane_Accent(const AIndex: Integer): TDEColor;
begin
  case AIndex of
    0: Result := C(0.235, 0.784, 0.886, 1.000);  { x264 ippp  - cyan }
    1: Result := C(0.235, 0.886, 0.588, 1.000);  { z264 ippp  - green }
    2: Result := C(1.000, 0.722, 0.251, 1.000);  { x264 intra - amber }
    3: Result := C(0.886, 0.392, 0.549, 1.000);  { z264 intra - rose }
  else
    Result := MutedColor;
  end;
end;

function Byte_Tint(const AIndex: Integer): TDEColor;
begin
  { Same hue as the lane, pulled down to about two thirds so the byte row never
    competes with the quality row above it. }
  case AIndex of
    0: Result := C(0.150, 0.480, 0.560, 1.000);
    1: Result := C(0.140, 0.520, 0.360, 1.000);
    2: Result := C(0.560, 0.420, 0.170, 1.000);
    3: Result := C(0.520, 0.240, 0.330, 1.000);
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

function Lane_Title_Of(const AIndex: Integer): string;
begin
  case AIndex of
    0: Result := 'X264  IPPP';
    1: Result := 'Z264  IPPP';
    2: Result := 'X264  INTRA';
    3: Result := 'Z264  INTRA';
  else
    Result := '';
  end;
end;

{ Key picture cadence per lane, mirroring what the encoder was told: the IPPP
  lanes repeat a key every GOP, the intra lanes code every picture as one. }
function Key_Of(const AIndex, AFrame: Integer): Boolean;
begin
  case AIndex of
    0, 1: Result := (AFrame mod PB_GOP) = 0;
  else
    Result := True;
  end;
end;

{ ------------------------------- the scene -------------------------------- }

constructor TPlayScene.Create;
var
  I, N: Integer;
  Meta: TDemoMeta;
  S: string;
  P, Wd, Ht: Integer;
begin
  Meta.FileBase := '_902_DecodePlaybackLab';
  Meta.Title := 'DECODE PLAYBACK LAB';
  Meta.Subtitle :=
    'four bitstreams, sixty decoded frames each: play them, scrub them, compare them';
  Meta.Description :=
    'The frames a decoder really produced, one quality measurement per frame, ' +
    'four lanes over one identical source.';

  inherited Create(Meta);
  PhaseCount := 1;

  { The executable's own folder is the only work directory, and every file is
    named from the executable, so the built folder can be copied anywhere. }
  FFilePrefix := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  FWorkDir := Command_Value('--work-dir');
  if FWorkDir = '' then
      FWorkDir := ExtractFilePath(ParamStr(0))
  else if ExtractFileDrive(FWorkDir) = '' then
      FWorkDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + FWorkDir;

  for I := 0 to PB_LANES - 1 do
    begin
      FReady[I] := False;
      for N := 0 to PB_FRAMES - 1 do
        begin
          FDec[I, N] := TMRaster.Create;
          FPn[I, N] := 0;
        end;
    end;
  for N := 0 to PB_FRAMES - 1 do
      FSrc[N] := TMRaster.Create;
  FSrcBuilt := False;

  FPicA := TBitmap.Create;
  FPicB := TBitmap.Create;
  FPicC := TBitmap.Create;
  FPicS := TBitmap.Create;
  FPicD := TBitmap.Create;
  FKeyA := -1;
  FKeyB := -1;
  FKeyC := -1;
  FKeyS := -1;
  FKeyD := -1;
  FDiff := TMRaster.Create;
  FDiffKey := -1;

  FA := 0;
  FB := 1;
  FC := 2;
  FMode := MODE_A;
  FPos := 0;
  FPlaying := False;
  FSpeed := 1.0;
  FLoop := True;
  FSplit := 0.5;
  FSplit2 := 0.75;
  FTour := False;
  FTourMs := 0;
  FQpValue := PB_QP;
  FWantW := SRC_W;
  FWantH := SRC_H;
  FSourceW := SRC_W;
  FSourceH := SRC_H;
  sizes_ready := False;

  { --size=480x360 (or --size=480, height follows the 4:3 the series uses). }
  S := Trim(Command_Value('--size'));
  if S <> '' then
    begin
      P := Pos('x', LowerCase(S));
      if P > 0 then
        begin
          Wd := StrToIntDef(Copy(S, 1, P - 1), FWantW);
          Ht := StrToIntDef(Copy(S, P + 1, MaxInt), FWantH);
        end
      else
        begin
          Wd := StrToIntDef(S, FWantW);
          Ht := Wd * 3 div 4;
        end;
      if (Wd >= 64) and (Ht >= 48) then
        begin
          FWantW := Wd and not 1;
          FWantH := Ht and not 1;
          FSourceW := FWantW;
          FSourceH := FWantH;
        end;
    end;
  FHotBtn := 0;
  FHotLane := -1;
end;

destructor TPlayScene.Destroy;
var
  I, N: Integer;
begin
  for I := 0 to PB_LANES - 1 do
    for N := 0 to PB_FRAMES - 1 do
        DisposeObject(FDec[I, N]);
  for N := 0 to PB_FRAMES - 1 do
      DisposeObject(FSrc[N]);
  DisposeObject(FDiff);
  FPicA.Free;
  FPicB.Free;
  FPicC.Free;
  FPicS.Free;
  FPicD.Free;
  inherited Destroy;
end;

function TPlayScene.Lane_Note(const AIndex: Integer): string;
begin
  case AIndex of
    0: Result := 'libx264  /  GOP 12  /  P predicted';
    1: Result := 'z264  /  key 12  /  deblocking on';
    2: Result := 'libx264  /  key 1  /  every picture intra';
    3: Result := 'z264  /  key 1';
  else
    Result := '';
  end;
end;

function TPlayScene.Lane_Foot(const AIndex: Integer): string;
var
  L: TPlayLane;
begin
  L := FLanes[AIndex];
  if not FReady[AIndex] then
    begin
      if not FRunning then
          Exit('not measured - press RUN');
      { The lanes run in a fixed order, so the one in flight is the first that
        is not ready and whose predecessor is.  Anything after it is queued,
        and saying so is better than showing it the current stage text. }
      if (AIndex = 0) or FReady[AIndex - 1] then
          Exit('encoding now')
      else
          Exit('queued');
    end;
  if not L.Ok then
      Exit('failed: ' + L.Detail);
  Result := Format('%d B   %s bpp   %.2f dB   %d frames',
    [L.Bytes, Bpp_Text(L), L.PsnrYuv, L.Decoded]);
end;

{ Frames per second implied by a wall-clock total for the whole clip. }
function Fps_Of(const AMs: Int64): Integer;
begin
  if AMs <= 0 then
      Exit(0);
  Result := Round(PB_FRAMES * 1000 / AMs);
end;

function TPlayScene.Bpp_Text(const AL: TPlayLane): string;
begin
  Result := FormatFloat('0.0000', AL.Bytes * 8 / (FSourceW * FSourceH * PB_FRAMES));
end;

function TPlayScene.Ready_Count: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to PB_LANES - 1 do
      if FReady[I] then
          Inc(Result);
end;

function TPlayScene.Frame_Index: Integer;
begin
  Result := Max(0, Min(PB_FRAMES - 1, Round(FPos)));
end;

function TPlayScene.Seat_Lane(const ASeat: Integer): Integer;
begin
  case ASeat of
    1: Result := FB;
    2: Result := FC;
  else
    Result := FA;
  end;
end;

function TPlayScene.Seat_Ready(const ASeat: Integer): Boolean;
var
  L: Integer;
begin
  L := Seat_Lane(ASeat);
  Result := (L >= 0) and (L < PB_LANES) and FReady[L];
end;

function TPlayScene.Byte_Heights(const AFrame: Integer): string;
var
  I, L: Integer;
  B: Int64;
  H: Double;
  S: string;
begin
  Result := '';
  if (AFrame < 0) or (AFrame >= PB_FRAMES) or (FByteRowH <= 0) then
      Exit;
  for I := 0 to 2 do
    begin
      if I > 0 then
          S := S + '/';
      if Seat_Ready(I) then
        begin
          L := Seat_Lane(I);
          B := FLanes[L].FrameBytes[AFrame];
          if B > 0 then
            begin
              H := (FByteRowH - 1) * (Log10(B / FByteBLo) / FByteBDec);
              if H < 1.5 then
                  H := 1.5;
              S := S + FormatFloat('0.0', H);
            end
          else
              S := S + '0';
        end
      else
          S := S + '-';
    end;
  Result := S;
end;

function TPlayScene.Frame_Psnr_At(const AIndex, AFrame: Integer): Double;
begin
  Result := 0;
  if (AIndex < 0) or (AIndex >= PB_LANES) or (not FReady[AIndex]) then
      Exit;
  if (AFrame < 0) or (AFrame >= PB_FRAMES) then
      Exit;
  Result := FPn[AIndex, AFrame];
end;

procedure TPlayScene.Ensure_Source;
var
  N: Integer;
begin
  if FSrcBuilt then
      Exit;
  FSrcBuilt := True;
  for N := 0 to PB_FRAMES - 1 do
      Build_Play_Frame_Size(FSrc[N], N, FSourceW, FSourceH);
end;

procedure TPlayScene.Bind_Picture(var ABitmap: TBitmap; var AKey: Integer;
  ARaster: TMRaster; const AKeyNow: Integer);
begin
  if ARaster = nil then
      Exit;
  if AKey = AKeyNow then
      Exit;
  if (ABitmap.Width <> ARaster.Width) or (ABitmap.Height <> ARaster.Height) then
      ABitmap.SetSize(ARaster.Width, ARaster.Height);
  MemoryBitmapToBitmap(ARaster, ABitmap);
  AKey := AKeyNow;
end;

{ |A - B| in the luma domain, gained and clamped.  Cached: scrubbing repaints
  many times per second and the subtraction is the only per-pixel work left. }
function TPlayScene.Diff_Raster(const AMode: Integer): TMRaster;
var
  X, Y, D, G: Integer;
  A_, B_: TMRaster;
  Key: Integer;
begin
  Result := nil;
  if (FA < 0) or (not FReady[FA]) or (FB < 0) or (not FReady[FB]) then
      Exit;
  Ensure_Source;
  Key := (Frame_Index * 100) + (FA * 10) + FB + IfThen(AMode = MODE_ERR, 5000, 0);
  if FDiffKey = Key then
      Exit(FDiff);
  if AMode = MODE_ERR then
      B_ := FSrc[Frame_Index]
  else
      B_ := FDec[FB, Frame_Index];
  A_ := FDec[FA, Frame_Index];
  if (A_ = nil) or (B_ = nil) then
      Exit;
  FDiff.SetSize(FSourceW, FSourceH);
  FDiff.ReadyBits;
  for Y := 0 to FSourceH - 1 do
    for X := 0 to FSourceW - 1 do
      begin
        D := RColorDistanceMax(A_[X, Y], B_[X, Y]);
        G := D * 8;
        if G > 255 then
            G := 255;
        FDiff[X, Y] := RColor(G, G, G, 255);
      end;
  FDiffKey := Key;
  Result := FDiff;
end;

{ ------------------------------- rendering -------------------------------- }

procedure TPlayScene.Render(D: TDrawEngine; const Ctx: TDemoContext);
var
  Body, Tool, Center, Right_, Rail: TDERect;
begin
  DrawHeader(D, Ctx, 'Z.FFMPEG  /  Z.H264  /  LIBX264',
    'DECODE PLAYBACK LAB',
    'every frame the decoder produced, playable, scrubbable, measurable',
    'Z.CODECS  /  PLAYBACK', 'EVERY FRAME  /  FOUR LANES');

  Body := ContentRect(Ctx);
  FBody := Body;

  Tool := RectV2(Body[0, 0], Body[0, 1], Body[1, 0], Body[0, 1] + TOOL_H);
  Draw_Toolbar(D, Tool);

  Rail := RectV2(Body[0, 0], Tool[1, 1] + 12, Body[0, 0] + RAIL_W, Body[1, 1]);
  Center := RectV2(Rail[1, 0] + 16, Tool[1, 1] + 12,
    Body[1, 0] - STAT_W - 16, Body[1, 1]);
  Right_ := RectV2(Body[1, 0] - STAT_W, Tool[1, 1] + 12, Body[1, 0], Body[1, 1]);

  { A very narrow window keeps the viewer usable by dropping the statistics
    panel instead of squeezing three columns into nothing. }
  if (Center[1, 0] - Center[0, 0]) < 320 then
      Center := RectV2(Rail[1, 0] + 16, Tool[1, 1] + 12, Body[1, 0], Body[1, 1]);

  FViewRect := RectV2(Center[0, 0], Center[0, 1], Center[1, 0],
    Center[1, 1] - TIME_H - 12);
  FTimeRect := RectV2(Center[0, 0], Center[1, 1] - TIME_H, Center[1, 0],
    Center[1, 1]);
  FRailRect := Rail;
  FStatRect := Right_;

  Draw_Rail(D, Rail);
  Draw_Viewer(D, FViewRect);
  Draw_Timeline(D, FTimeRect);
  if (Right_[1, 0] - Right_[0, 0]) > 260 then
      Draw_Stats(D, Right_);

  DrawFooter(D, Ctx,
    Format('four lanes over one source  /  %d x %d, %d frames  /  every PSNR ' +
    'measured on the decoder''s own yuv420p planes  /  %d of %d lanes decoded ' +
    'and kept in memory', [FSourceW, FSourceH, PB_FRAMES, Ready_Count, PB_LANES]),
    'DECODE PLAYBACK LAB');
end;

procedure TPlayScene.Draw_Toolbar(D: TDrawEngine; const AR: TDERect);
var
  L, R, T_, B, Mid, X, W: Single;
  Ink, Dim: TDEColor;
  I: Integer;

  procedure Btn(const Br: TDERect; const S: string; AEnabled: Boolean;
    AAccent: TDEColor; AHot: Boolean; ASelected: Boolean);
  var
    F, Txt: TDEColor;
  begin
    if ASelected then
        F := C(0.10, 0.16, 0.21, 1.0)
    else if not AEnabled then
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
        Txt := AAccent
    else if AEnabled then
        Txt := Ink
    else
        Txt := C(0.34, 0.38, 0.44, 1.0);
    TextCenter(D, Br, S, 10, Txt);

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
  Ink := InkColor;
  Dim := MutedColor;

  X := L + 16;
  FRunRect := RectV2(X, Mid - 15, X + 86, Mid + 15);
  Btn(FRunRect, 'RUN', not FRunning, GreenColor, FHotBtn = 1, False);
  X := X + 94;
  FStopRect := RectV2(X, Mid - 15, X + 86, Mid + 15);
  Btn(FStopRect, 'STOP', FRunning, PinkColor, FHotBtn = 2, False);

  X := X + 102;
  FPrevRect := RectV2(X, Mid - 15, X + 54, Mid + 15);
  Btn(FPrevRect, 'PREV', Ready_Count > 0, AccentColor, FHotBtn = 3, False);
  X := X + 62;
  FPlayRect := RectV2(X, Mid - 15, X + 78, Mid + 15);
  if FPlaying then
      Btn(FPlayRect, 'PAUSE', Ready_Count > 0, AmberColor, FHotBtn = 4, False)
  else
      Btn(FPlayRect, 'PLAY', Ready_Count > 0, GreenColor, FHotBtn = 4, False);
  X := X + 86;
  FNextRect := RectV2(X, Mid - 15, X + 54, Mid + 15);
  Btn(FNextRect, 'NEXT', Ready_Count > 0, AccentColor, FHotBtn = 5, False);

  { Speed: four chips, the active one lit.  Speed is a view setting, so it can
    be changed before anything has been decoded. }
  X := X + 70;
  for I := 0 to 3 do
    begin
      FSpeedRect[I] := RectV2(X, Mid - 15, X + 54, Mid + 15);
      Btn(FSpeedRect[I], SPEED_NAME[I], True, VioletColor,
        FHotBtn = 10 + I, Abs(FSpeed - SPEEDS[I]) < 0.001);
      X := X + 60;
    end;

  { View mode: six chips.  A and SPLIT and DIFF are the working modes; TRI
    puts three lanes side by side; BLINK and ERR exist because the eye finds
    different errors than a number does. }
  X := X + 16;
  for I := 0 to 5 do
    begin
      FModeRect[I] := RectV2(X, Mid - 15, X + 60, Mid + 15);
      Btn(FModeRect[I], MODE_NAME[I], True, AccentColor, FHotBtn = 20 + I,
        FMode = I);
      X := X + 66;
    end;

  X := X + 14;
  FLoopRect := RectV2(X, Mid - 15, X + 60, Mid + 15);
  Btn(FLoopRect, 'LOOP', True, GreenColor, FHotBtn = 30, FLoop);
  X := X + 60;

  { Tour walks the five comparing views on a timer: a viewer who touches
    nothing still sees every mode, and an unattended screen is never stuck on
    one picture. }
  X := X + 8;
  FTourRect := RectV2(X, Mid - 15, X + 56, Mid + 15);
  Btn(FTourRect, 'TOUR', True, VioletColor, FHotBtn = 31, FTour);
  X := X + 56;

  { The status line takes whatever is left: a stage line and a progress bar
    while the encoders work, a result line afterwards. }
  X := X + 14;
  W := R - 16 - X;
  if W > 120 then
    begin
      if FRunning then
        begin
          TextAt(D, X, Mid - 14, W, FStage, 10, C(0.86, 0.88, 0.93, 1.0));
          D.FillBox(RectV2(X, Mid + 6, X + W, Mid + 12),
            C(0.14, 0.17, 0.21, 1.0));
          if FStageTotal > 0 then
              D.FillBox(RectV2(X, Mid + 6,
                X + W * Min(1.0, FStageNo / FStageTotal), Mid + 12), GreenColor);
          TextAt(D, X, Mid + 13, W, Format('%d / %d stages',
            [FStageNo, FStageTotal]), 8, Dim);
        end
      else if FLoadError <> '' then
          TextAt(D, X, Mid - 8, W, FLoadError, 10, PinkColor)
      else if FStatus <> '' then
          TextAt(D, X, Mid - 8, W, FStatus, 11, C(0.35, 0.93, 0.61, 1.0))
      else
          TextAt(D, X, Mid - 8, W,
            'space plays   drag strip to scrub   m view   s saves png',
            10, Dim);
    end;
end;

procedure TPlayScene.Draw_Rail(D: TDrawEngine; const AR: TDERect);
var
  I: Integer;
  R, Chip: TDERect;
  Gap, CardH, X: Single;
  Accent: TDEColor;
  L: TPlayLane;
  Txt: TDEColor;

  procedure ChipDraw(const Q: TDERect; const S: string; AOn: Boolean;
    AAccent: TDEColor; AHot: Boolean);
  var
    Stroke, Txt: TDEColor;
  begin
    if AOn then
      begin
        D.FillBox(Q, AAccent);
        TextCenter(D, Q, S, 9, C(0.03, 0.05, 0.07, 1.0));
      end
    else
      begin
        if AHot then
            Stroke := AAccent
        else
            Stroke := C(0.24, 0.29, 0.36, 1.0);
        if AHot then
            Txt := AAccent
        else
            Txt := C(0.62, 0.68, 0.76, 1.0);
        D.FillBox(Q, C(0.085, 0.105, 0.13, 1.0));
        D.DrawBox(Q, Stroke, 1);
        TextCenter(D, Q, S, 9, Txt);
      end;
  end;

begin
  Gap := 10;
  CardH := (AR[1, 1] - AR[0, 1] - Gap * 3) / 4;
  for I := 0 to PB_LANES - 1 do
    begin
      R := RectV2(AR[0, 0], AR[0, 1] + I * (CardH + Gap), AR[1, 0],
        AR[0, 1] + I * (CardH + Gap) + CardH);
      FLaneRect[I] := R;
      Accent := Lane_Accent(I);
      L := FLanes[I];

      Panel(D, R, C(0.048, 0.060, 0.078, 1.0), C(0.17, 0.22, 0.29, 0.9), 1);
      D.FillBox(RectV2(R[0, 0], R[0, 1], R[0, 0] + 3, R[1, 1]), Accent);

      TextAt(D, R[0, 0] + 14, R[0, 1] + 8, 182, Lane_Title_Of(I), 13, InkColor);
      TextAt(D, R[0, 0] + 14, R[0, 1] + 27, 186, Lane_Note(I), 9, MutedColor);

      if FReady[I] and L.Ok then
        begin
          TextAt(D, R[0, 0] + 14, R[0, 1] + 52, 204,
            Format('%d B   %s bpp', [L.Bytes, Bpp_Text(L)]), 10, InkColor);
          TextAt(D, R[0, 0] + 14, R[0, 1] + 68, 204,
            Format('%.2f dB   worst %.2f', [L.PsnrYuv, L.PsnrWorst]), 10, Accent);
          { Throughput, so a bigger frame has a price tag next to it. }
          TextAt(D, R[0, 0] + 14, R[0, 1] + 86, 204,
            Format('enc %d fps  dec %d fps', [Fps_Of(L.EncodeMs), Fps_Of(L.DecodeMs)]),
            9, MutedColor);
        end
      else
        begin
          if FRunning then
              Txt := C(0.62, 0.80, 0.92, 1.0)
          else
              Txt := MutedColor;
          TextAt(D, R[0, 0] + 14, R[0, 1] + 52, 204, Lane_Foot(I), 9, Txt);
        end;

      { A / B / C chips: the three seats the viewer can put a lane in. }
      X := R[1, 0] - 82;
      FChipARect[I] := RectV2(X, R[0, 1] + 8, X + 22, R[0, 1] + 26);
      FChipBRect[I] := RectV2(X + 25, R[0, 1] + 8, X + 47, R[0, 1] + 26);
      FChipCRect[I] := RectV2(X + 50, R[0, 1] + 8, X + 72, R[0, 1] + 26);
      ChipDraw(FChipARect[I], 'A', FA = I, Accent, FHotLane = I);
      ChipDraw(FChipBRect[I], 'B', FB = I, Accent, FHotLane = I);
      ChipDraw(FChipCRect[I], 'C', FC = I, Accent, FHotLane = I);

      { Where the playhead is, on the lane that is playing. }
      if FReady[I] and (I = FA) and FPlaying then
          D.FillBox(RectV2(R[0, 0] + 3, R[1, 1] - 3, R[1, 0] - 1, R[1, 1]),
            Accent);

      if (I = FA) or (I = FB) or (I = FC) then
          D.DrawBox(R, Accent, IfThen(I = FA, 2, 1));

      if not FReady[I] and FRunning then
          D.FillBox(RectV2(R[0, 0] + 14, R[1, 1] - 10,
            R[0, 0] + 14 + (R[1, 0] - R[0, 0] - 28) *
            ((FNowCounter mod 60) / 60), R[1, 1] - 7), Accent);
    end;
end;

procedure TPlayScene.Draw_Viewer(D: TDrawEngine; const AR: TDERect);
var
  SW, SH, AW, AH, Scale, DW, DH, X0, Y0, CutX, CutX2, F, C1, C2: Single;
  FI, Other: Integer;
  ShowB: Boolean;
  PvA, PvB, PvC: TMRaster;
  BmpA, BmpB: TBitmap;
  Msg: string;
  PvRect: TDERect;

  procedure Pic(const ABmp: TBitmap; const ARaster: TMRaster;
    const ASrcX0, ASrcX1, ADstX0, ADstX1: Single);
  begin
    D.DrawPicture(ABmp,
      RectV2(ASrcX0 * ARaster.Width / FSourceW, 0, ASrcX1 * ARaster.Width / FSourceW,
      ARaster.Height), RectV2(ADstX0, Y0, ADstX1, Y0 + DH), 1.0);
  end;

  { Caption for one slice of the three way view, on its own dark chip. }
  procedure Slice_Tag(const ATag: string; const ALane: Integer;
    const AL, AR2: Single);
  var
    W2: Single;
    S2: string;
  begin
    W2 := AR2 - AL - 12;
    if W2 < 22 then
        Exit;
    if W2 >= 176 then
        S2 := Format('%s  %s  %.2f dB', [ATag, Lane_Title_Of(ALane),
          Frame_Psnr_At(ALane, FI)])
    else if W2 >= 70 then
        S2 := Format('%s  %.2f dB', [ATag, Frame_Psnr_At(ALane, FI)])
    else
        S2 := ATag;
    D.FillBox(RectV2(AL + 4, Y0 + 5, AL + 4 + Min(W2, 208), Y0 + 26),
      C(0.02, 0.03, 0.05, 0.74));
    TextAt(D, AL + 10, Y0 + 9, Min(W2, 208) - 6, S2, 9, Lane_Accent(ALane));
  end;

begin
  Panel(D, AR, C(0.020, 0.026, 0.036, 1.0), C(0.15, 0.19, 0.25, 1.0), 1);

  FI := Frame_Index;
  ShowB := (FMode = MODE_BLINK) or (FMode = MODE_SPLIT) or
    (FMode = MODE_DIFF) or (FMode = MODE_ERR) or (FMode = MODE_TRI);
  Other := FB;
  if (FMode = MODE_BLINK) and (FReady[FA]) and (FReady[FB]) then
    begin
      { Two thirds of a second per side: fast enough to see, slow enough that
        the eye can land on the difference. }
      if (FBlinkMs div 340) mod 2 = 1 then
          Other := FA;
      if (FBlinkMs div 340) mod 2 = 1 then
          ShowB := False
      else
          ShowB := True;
    end;

  PvA := nil;
  PvB := nil;
  if FReady[FA] and (FMode <> MODE_ERR) then
      PvA := FDec[FA, FI];
  if FReady[FA] and (FMode = MODE_ERR) then
    begin
      Ensure_Source;
      PvA := FSrc[FI];
    end;
  if ShowB and FReady[Other] and (FMode <> MODE_ERR) then
      PvB := FDec[Other, FI];
  PvC := nil;
  if (FMode = MODE_TRI) and FReady[FC] then
      PvC := FDec[FC, FI];

  { Letterboxed picture area: 4:3 content in whatever rectangle is left. }
  AW := AR[1, 0] - AR[0, 0] - 24;
  AH := AR[1, 1] - AR[0, 1] - 24;
  Scale := Min(AW / FSourceW, AH / FSourceH);
  DW := FSourceW * Scale;
  DH := FSourceH * Scale;
  X0 := AR[0, 0] + (AR[1, 0] - AR[0, 0] - DW) * 0.5;
  Y0 := AR[0, 1] + (AR[1, 1] - AR[0, 1] - DH) * 0.5;
  FPicRect := RectV2(X0, Y0, X0 + DW, Y0 + DH);
  { Divider order is not the seat order: the viewer may have dragged one past
    the other, so the slices are always sorted left to right. }
  C1 := Min(FSplit, FSplit2);
  C2 := Max(FSplit, FSplit2);

  Msg := '';
  if Ready_Count = 0 then
      Msg := 'press RUN: four lanes encode, decode and land here one at a time'
  else if (FMode <> MODE_ERR) and (not FReady[FA]) then
      Msg := 'lane ' + IntToStr(FA + 1) + ' is still being measured'
  else if (FMode = MODE_TRI) and ((not FReady[FB]) or (not FReady[FC])) then
      Msg := 'TRI needs three decoded lanes: lane ' +
        IntToStr(IfThen(not FReady[FB], FB + 1, FC + 1)) + ' is still working';

  if Msg <> '' then
    begin
      TextCenter(D, AR, Msg, 13, MutedColor);
      D.DrawBox(FPicRect, C(0.18, 0.24, 0.32, 0.8), 1);
      Exit;
    end;

  if FMode = MODE_DIFF then
    begin
      PvA := Diff_Raster(MODE_DIFF);
      PvB := nil;
      if PvA <> nil then
          Bind_Picture(FPicD, FKeyD, PvA, FDiffKey);
      if PvA <> nil then
          D.DrawPicture(FPicD, RectV2(0, 0, FSourceW, FSourceH), FPicRect, 1.0);
    end
  else if FMode = MODE_ERR then
    begin
      PvA := Diff_Raster(MODE_ERR);
      PvB := nil;
      if PvA <> nil then
          Bind_Picture(FPicD, FKeyD, PvA, FDiffKey);
      if PvA <> nil then
          D.DrawPicture(FPicD, RectV2(0, 0, FSourceW, FSourceH), FPicRect, 1.0);
    end
  else if (FMode = MODE_TRI) and (PvA <> nil) and (PvB <> nil) and
    (PvC <> nil) then
    begin
      { Three lanes, two dividers.  The dividers only decide how wide each
        slice is; the order (A, B, C) never changes, so the eye can learn the
        layout once and keep it. }
      Bind_Picture(FPicA, FKeyA, PvA, FA * 1000 + FI);
      Bind_Picture(FPicB, FKeyB, PvB, FB * 1000 + FI);
      Bind_Picture(FPicC, FKeyC, PvC, FC * 1000 + FI);
      CutX := X0 + DW * C1;
      CutX2 := X0 + DW * C2;
      D.DrawPicture(FPicA, RectV2(0, 0, FSourceW * C1, FSourceH),
        RectV2(X0, Y0, CutX, Y0 + DH), 1.0);
      D.DrawPicture(FPicB, RectV2(FSourceW * C1, 0, FSourceW * C2, FSourceH),
        RectV2(CutX, Y0, CutX2, Y0 + DH), 1.0);
      D.DrawPicture(FPicC, RectV2(FSourceW * C2, 0, FSourceW, FSourceH),
        RectV2(CutX2, Y0, X0 + DW, Y0 + DH), 1.0);
      D.DrawLine(Vec2(CutX, Y0), Vec2(CutX, Y0 + DH),
        C(1.0, 0.95, 0.90, 0.9), 1);
      D.DrawLine(Vec2(CutX2, Y0), Vec2(CutX2, Y0 + DH),
        C(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX - 8, Y0 + DH * 0.5 - 8, CutX + 8,
        Y0 + DH * 0.5 + 8), C(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX - 8, Y0 + DH * 0.5 - 8, CutX + 8,
        Y0 + DH * 0.5 + 8), C(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX2 - 8, Y0 + DH * 0.5 - 8, CutX2 + 8,
        Y0 + DH * 0.5 + 8), C(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX2 - 8, Y0 + DH * 0.5 - 8, CutX2 + 8,
        Y0 + DH * 0.5 + 8), C(1.0, 0.95, 0.90, 0.9), 1);
    end
  else if (FMode = MODE_SPLIT) and (PvA <> nil) and (PvB <> nil) then
    begin
      Bind_Picture(FPicA, FKeyA, PvA, FA * 1000 + FI);
      Bind_Picture(FPicB, FKeyB, PvB, Other * 1000 + FI);
      CutX := X0 + DW * FSplit;
      D.DrawPicture(FPicA, RectV2(0, 0, FSourceW * FSplit, FSourceH),
        RectV2(X0, Y0, CutX, Y0 + DH), 1.0);
      D.DrawPicture(FPicB, RectV2(FSourceW * FSplit, 0, FSourceW, FSourceH),
        RectV2(CutX, Y0, X0 + DW, Y0 + DH), 1.0);
      D.DrawLine(Vec2(CutX, Y0), Vec2(CutX, Y0 + DH),
        C(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX - 9, Y0 + DH * 0.5 - 9, CutX + 9,
        Y0 + DH * 0.5 + 9), C(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX - 9, Y0 + DH * 0.5 - 9, CutX + 9,
        Y0 + DH * 0.5 + 9), C(1.0, 0.95, 0.90, 0.9), 1);
      TextAt(D, CutX - 4, Y0 + DH * 0.5 - 7, 20, '|', 10, InkColor);
    end
  else
    begin
      if PvA <> nil then
        begin
          Bind_Picture(FPicA, FKeyA, PvA,
            IfThen(FMode = MODE_ERR, -5000 - FI, FA * 1000 + FI));
          D.DrawPicture(FPicA, RectV2(0, 0, FSourceW, FSourceH), FPicRect, 1.0);
        end;
    end;

  D.DrawBox(FPicRect, C(0.28, 0.40, 0.54, 0.9), 1);

  { Overlays: what is being shown and where the playhead is.  Both strips carry
    a scrim, because white text over a bright frame is unreadable and the
    numbers matter more than the pixel under them. }
  D.FillBox(RectV2(X0, Y0, X0 + DW, Y0 + 42), C(0.02, 0.03, 0.05, 0.55));
  D.FillBox(RectV2(X0, Y0 + DH - 50, X0 + 480, Y0 + DH),
    C(0.02, 0.03, 0.05, 0.62));

  { The lane chip only names one lane, so it is left out of every mode that
    shows two: the A and B labels under it already say who is who. }
  if (FMode = MODE_A) or (FMode = MODE_BLINK) then
      TextAt(D, X0 + 8, Y0 + 7, 340,
        Format('%s   %s', [Lane_Title_Of(FA),
        IfThen(Key_Of(FA, FI), 'I PICTURE', 'P PICTURE')]), 10,
        C(0.95, 0.97, 1.0, 1.0))
  else if FMode = MODE_TRI then
    begin
      { One caption per slice, each on its own dark chip: a 9 pt coloured label
        directly on a bright frame disappears, and the label has to survive a
        slice dragged down to a fifth of the picture.  So the caption drops its
        title, then its number, as the slice narrows. }
      Slice_Tag('A', FA, X0, X0 + DW * C1);
      Slice_Tag('B', FB, X0 + DW * C1, X0 + DW * C2);
      Slice_Tag('C', FC, X0 + DW * C2, X0 + DW);
    end
  else if FMode = MODE_SPLIT then
    begin
      TextAt(D, X0 + 8, Y0 + 24, 300, 'A  ' + Lane_Title_Of(FA), 9,
        Lane_Accent(FA));
      TextAt(D, X0 + DW - 190, Y0 + 24, 182, 'B  ' + Lane_Title_Of(FB), 9,
        Lane_Accent(FB));
    end
  else if FMode = MODE_DIFF then
      TextAt(D, X0 + 8, Y0 + 8, 460,
        'difference   ' + Lane_Title_Of(FA) + '  -  ' + Lane_Title_Of(FB) +
        '   x8, luma', 10, InkColor)
  else if FMode = MODE_ERR then
      TextAt(D, X0 + 8, Y0 + 8, 460,
        'error against the source   x8, luma', 10, InkColor)
  else if FMode = MODE_BLINK then
      TextAt(D, X0 + 8, Y0 + 24, 460,
        'blinking ' + Lane_Title_Of(FA) + '  /  ' + Lane_Title_Of(FB), 9,
        MutedColor);

  TextAt(D, X0 + 8, Y0 + DH - 42, 420,
    Format('FRAME %d / %d   %.3f s of 2.400', [FI, PB_FRAMES - 1, FI / PB_FPS]),
    10, C(0.92, 0.94, 0.98, 1.0));
  if FReady[FA] then
      TextAt(D, X0 + 8, Y0 + DH - 26, 460,
        Format('PSNR YUV %.2f dB for this frame   %s', [Frame_Psnr_At(FA, FI),
        IfThen(Key_Of(FA, FI), 'key', 'predicted')]), 9, Lane_Accent(FA));
  { Play state as a pill on the frame itself, so it survives a bright picture
    and never runs into the picture edge.  In TRI the top right belongs to the
    C caption, so the pill drops to the bottom right there. }
  if FMode = MODE_TRI then
      PvRect := RectV2(X0 + DW - 80, Y0 + DH - 26, X0 + DW - 6, Y0 + DH - 7)
  else
      PvRect := RectV2(X0 + DW - 80, Y0 + 6, X0 + DW - 6, Y0 + 25);
  D.FillBox(PvRect, C(0.02, 0.03, 0.05, 0.66));
  if FPlaying then
    begin
      D.DrawBox(PvRect, C(0.35, 0.93, 0.61, 0.8), 1);
      TextCenter(D, PvRect, 'PLAYING', 8, C(0.45, 0.96, 0.68, 1.0));
    end
  else
    begin
      D.DrawBox(PvRect, C(0.45, 0.50, 0.58, 0.8), 1);
      TextCenter(D, PvRect, 'PAUSED', 8, C(0.72, 0.76, 0.82, 1.0));
    end;
end;

procedure TPlayScene.Draw_Timeline(D: TDrawEngine; const AR: TDERect);
var
  I, N, LN: Integer;
  Track: TDERect;
  VMin, VMax, V, Y, BarW, X, PH, FX, Sub: Single;
  H, PS0, PS1, BY0, BY1, H2: Single;
  BMax: Int64;
  BLo: Int64;
  BDec: Double;
  P: Double;
  Accent: TDEColor;
begin
  Panel(D, AR, C(0.036, 0.046, 0.060, 1.0), C(0.16, 0.20, 0.26, 1.0), 1);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 8, 150, 'QUALITY TRACK', 9, MutedColor);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 24, 160,
    IfThen(Ready_Count > 0, 'PSNR YUV / frame', 'no lane yet'), 9, MutedColor);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 40, 170,
    IfThen(Ready_Count > 0, 'bytes / frame, log', 'press RUN'), 9,
    C(0.30, 0.38, 0.46, 1.0));

  Track := RectV2(AR[0, 0] + 150, AR[0, 1] + 8, AR[1, 0] - 44, AR[1, 1] - 8);
  FTrackRect := Track;
  D.FillBox(Track, C(0.026, 0.032, 0.042, 1.0));

  if (Ready_Count = 0) or (not FReady[FA]) then
    begin
      TextCenter(D, Track, 'the track fills as soon as a lane is decoded', 10,
        C(0.32, 0.38, 0.46, 1.0));
      Exit;
    end;

  VMin := 100;
  VMax := 0;
  for N := 0 to PB_FRAMES - 1 do
    begin
      P := FPn[FA, N];
      if P < VMin then
          VMin := P;
      if P > VMax then
          VMax := P;
    end;
  if VMax - VMin < 3 then
    begin
      VMin := VMin - 1.5;
      VMax := VMax + 1.5;
    end;
  { One shared scale for both lanes: a curve that re-scaled itself per scrub
    would make every frame look equally good. }
  VMin := Floor(VMin - 1);
  VMax := Ceil(VMax + 1);

  BarW := (Track[1, 0] - Track[0, 0]) / PB_FRAMES;
  Accent := Lane_Accent(FA);

  { Two rows in one strip: the quality above, the bytes that bought it below.
    Same sixty columns, so an I frame is a tall bar in both at once. }
  H := Track[1, 1] - Track[0, 1];
  PS0 := Track[0, 1] + 2;
  PS1 := Track[0, 1] + H * 0.52;
  BY1 := Track[1, 1] - 2;
  BY0 := PS1 + 6;
  D.FillBox(RectV2(Track[0, 0], BY0 - 4, Track[1, 0], BY0 - 3),
    C(0.13, 0.16, 0.21, 1.0));

  { The byte row carries every seat that is on screen, not just A: the three
    numbers are the whole point of the three-way view, so they get three
    sub-columns in the same sixty slots and keep their lane colour, darkened
    so the row still reads as the calmer of the two. }
  BMax := 1;
  for N := 0 to PB_FRAMES - 1 do
    for I := 0 to 2 do
      if Seat_Ready(I) and (FLanes[Seat_Lane(I)].FrameBytes[N] > BMax) then
          BMax := FLanes[Seat_Lane(I)].FrameBytes[N];
  { An I frame is forty times a P frame here, so a linear byte row is five
    spikes and a flat line.  The row is logarithmic and says so: the shape of
    the spikes survives, and the P frames stay visible. }
  BLo := BMax div 1000;
  if BLo < 1 then
      BLo := 1;
  BDec := Log10(BMax / BLo);
  if BDec < 0.1 then
      BDec := 0.1;
  FByteRowH := BY1 - BY0;
  FByteBMax := BMax;
  FByteBLo := BLo;
  FByteBDec := BDec;

  for N := 0 to PB_FRAMES - 1 do
    begin
      X := Track[0, 0] + N * BarW;
      V := FPn[FA, N];
      Y := PS1 - (PS1 - PS0) * (V - VMin) / (VMax - VMin);
      D.FillBox(RectV2(X + 0.5, Y, X + BarW - 1.5, PS1), Accent);
      { The second lane, when there is one, is a hairline over the bars so the
        two curves can be read against each other without a legend. }
      if FReady[FB] and (FB <> FA) then
        begin
          V := FPn[FB, N];
          Y := PS1 - (PS1 - PS0) * (V - VMin) / (VMax - VMin);
          D.FillBox(RectV2(X, Y - 1, X + BarW - 1, Y), Lane_Accent(FB));
        end;
      { Bytes of this picture, from the access unit index rather than a guess:
        the sixty numbers add up to the file length.  Up to three seats share
        the slot, left to right A, B, C. }
      Sub := (BarW - 1) / 3;
      for I := 0 to 2 do
        if Seat_Ready(I) then
          begin
            LN := Seat_Lane(I);
            if FLanes[LN].FrameBytes[N] > 0 then
              begin
                H2 := (BY1 - BY0 - 1) *
                  (Log10(FLanes[LN].FrameBytes[N] / BLo) / BDec);
                D.FillBox(RectV2(X + 0.5 + I * Sub, BY1 - Max(1.5, H2),
                  X + 0.5 + (I + 1) * Sub - 0.7, BY1), Byte_Tint(LN));
              end;
          end;
      if Key_Of(FA, N) then
          D.FillBox(RectV2(X + 1, PS1 - 3, X + BarW - 2, PS1),
            C(0.92, 0.95, 1.0, 0.9));
    end;

  { Scale labels live in their own column so the bars never run over them. }
  TextAt(D, Track[1, 0] + 6, PS0 - 1, 40, FormatFloat('0', VMax), 8,
    C(0.42, 0.50, 0.60, 1.0));
  TextAt(D, Track[1, 0] + 6, PS1 - 11, 40, FormatFloat('0', VMin), 8,
    C(0.42, 0.50, 0.60, 1.0));
  TextAt(D, Track[1, 0] + 6, BY1 - 11, 40, FormatFloat('0', BMax / 1024) + 'k', 8,
    C(0.34, 0.44, 0.58, 1.0));

  { Playhead. }
  PH := Track[0, 0] + (Track[1, 0] - Track[0, 0]) * (FPos + 0.5) / PB_FRAMES;
  PH := Max(Track[0, 0], Min(Track[1, 0], PH));
  D.FillBox(RectV2(PH - 1, Track[0, 1], PH + 1, Track[1, 1]),
    C(1.0, 0.42, 0.55, 1.0));
  D.FillEllipse(RectV2(PH - 4, Track[0, 1] - 4, PH + 4, Track[0, 1] + 4),
    C(1.0, 0.42, 0.55, 1.0));

  FX := PH;
  if FX < Track[0, 0] + 30 then
      FX := Track[0, 0] + 30;
  if FX > Track[1, 0] - 60 then
      FX := Track[1, 0] - 60;
  { The frame number used to be naked text over the bars and read like a data
    label.  It gets its own plate now, so it is a cursor readout and nothing
    else. }
  D.FillBox(RectV2(FX - 31, Track[0, 1] + 3, FX + 29, Track[0, 1] + 16),
    C(0.05, 0.06, 0.08, 0.88));
  TextAt(D, FX - 30, Track[0, 1] + 4, 60, IntToStr(Frame_Index), 9,
    C(1.0, 0.72, 0.78, 1.0));
end;

procedure TPlayScene.Draw_Stats(D: TDrawEngine; const AR: TDERect);
var
  I, FI: Integer;
  Y, H, SR: Single;
  L: TPlayLane;
  Accent: TDEColor;
  Txt: TDEColor;
  Head: TDEColor;
  SlowFps, IFps: Integer;
  Held: Int64;
  IndexOk: Boolean;
begin
  Panel(D, AR, C(0.036, 0.046, 0.060, 1.0), C(0.16, 0.20, 0.26, 1.0), 1);
  D.FillBox(RectV2(AR[0, 0], AR[0, 1], AR[0, 0] + 3, AR[1, 1]), AccentColor);

  FI := Frame_Index;
  TextAt(D, AR[0, 0] + 16, AR[0, 1] + 10, 160, 'AT THE PLAYHEAD', 9, MutedColor);

  { Source size, on the header row: it is a property of the run, not of the
    frame, so it sits above the playhead rather than among the numbers. }
  SR := AR[1, 0] - 16 - (SIZE_COUNT * 44 + (SIZE_COUNT - 1) * 6);
  TextAt(D, SR - 34, AR[0, 1] + 10, 30, 'SRC', 9, MutedColor);
  for I := 0 to SIZE_COUNT - 1 do
      FSizeRect[I] := RectV2(SR + I * 50, AR[0, 1] + 8, SR + I * 50 + 44,
        AR[0, 1] + 26);
  for I := 0 to SIZE_COUNT - 1 do
    begin
      if (FWantW = SIZE_W[I]) and (FWantH = SIZE_H[I]) then
        begin
          D.FillBox(FSizeRect[I], AccentColor);
          TextCenter(D, FSizeRect[I], IntToStr(SIZE_W[I]), 9,
            C(0.03, 0.05, 0.07, 1.0));
        end
      else
        begin
          { A size cannot change mid run, so the chips read as disabled while
            the worker is busy rather than accepting a click and ignoring it. }
          if FRunning then
            begin
              Head := C(0.16, 0.19, 0.23, 1.0);
              Txt := C(0.34, 0.38, 0.44, 1.0);
            end
          else
            begin
              Head := C(0.24, 0.29, 0.36, 1.0);
              Txt := C(0.62, 0.68, 0.76, 1.0);
            end;
          D.FillBox(FSizeRect[I], C(0.085, 0.105, 0.13, 1.0));
          D.DrawBox(FSizeRect[I], Head, 1);
          TextCenter(D, FSizeRect[I], IntToStr(SIZE_W[I]), 9, Txt);
        end;
    end;

  TextAt(D, AR[0, 0] + 16, AR[0, 1] + 26, 200, Format('FRAME %d', [FI]), 26,
    InkColor);
  TextAt(D, AR[0, 0] + 176, AR[0, 1] + 38, 120, Format('of %d', [PB_FRAMES]),
    10, MutedColor);

  Y := AR[0, 1] + 70;
  if FReady[FA] then
    begin
      TextAt(D, AR[0, 0] + 16, Y, 260, 'A   ' + Lane_Title_Of(FA), 10,
        Lane_Accent(FA));
      TextAt(D, AR[0, 0] + 300, Y - 3, 76,
        FormatFloat('0.00', Frame_Psnr_At(FA, FI)), 14, InkColor);
      TextAt(D, AR[0, 0] + 16, Y + 16, 320,
        Format('%s   %s', [IfThen(Key_Of(FA, FI), 'key picture', 'predicted'),
        IfThen(FLanes[FA].FrameBytes[FI] > 0,
        IntToStr(FLanes[FA].FrameBytes[FI]) + ' B this frame', 'bytes not indexed')]),
        9, MutedColor);
    end
  else
      TextAt(D, AR[0, 0] + 16, Y, 340, 'lane A has not been decoded yet', 10,
        MutedColor);

  Y := Y + 40;
  if FReady[FB] and (FB <> FA) then
    begin
      TextAt(D, AR[0, 0] + 16, Y, 260, 'B   ' + Lane_Title_Of(FB), 10,
        Lane_Accent(FB));
      TextAt(D, AR[0, 0] + 300, Y - 3, 76,
        FormatFloat('0.00', Frame_Psnr_At(FB, FI)), 14, InkColor);
      TextAt(D, AR[0, 0] + 16, Y + 16, 340,
        Format('A - B  %s dB at this frame',
        [FormatFloat('+0.00;-0.00', Frame_Psnr_At(FA, FI) - Frame_Psnr_At(FB, FI))]),
        9, C(0.72, 0.78, 0.86, 1.0));
    end
  else
      TextAt(D, AR[0, 0] + 16, Y, 340,
        'B empty - click a card''s B chip', 9, MutedColor);

  { The third seat only exists in the three way view, and only earns a row
    there: everywhere else C is a chip the viewer has not used yet. }
  if (FMode = MODE_TRI) and FReady[FC] and (FC <> FA) and (FC <> FB) then
    begin
      Y := Y + 34;
      TextAt(D, AR[0, 0] + 16, Y, 260, 'C   ' + Lane_Title_Of(FC), 10,
        Lane_Accent(FC));
      TextAt(D, AR[0, 0] + 300, Y - 3, 76,
        FormatFloat('0.00', Frame_Psnr_At(FC, FI)), 14, InkColor);
    end;

  Y := Y + 44;
  D.DrawLine(Vec2(AR[0, 0] + 16, Y - 10), Vec2(AR[1, 0] - 16, Y - 10),
    C(0.16, 0.20, 0.25, 1.0), 1);
  TextAt(D, AR[0, 0] + 16, Y, 200, 'LANES', 9, MutedColor);
  TextAt(D, AR[0, 0] + 220, Y, 120, 'BYTES', 9, MutedColor);
  TextAt(D, AR[0, 0] + 312, Y, 80, 'YUV dB', 9, MutedColor);
  Y := Y + 18;

  H := Min(34, Max(22, (AR[1, 1] - Y - 70) / 4));
  for I := 0 to PB_LANES - 1 do
    begin
      L := FLanes[I];
      Accent := Lane_Accent(I);
      if FReady[I] then
          Txt := Accent
      else
          Txt := C(0.30, 0.36, 0.44, 1.0);
      TextAt(D, AR[0, 0] + 16, Y, 200, Lane_Title_Of(I), 10, Txt);
      if FReady[I] and L.Ok then
        begin
          TextAt(D, AR[0, 0] + 220, Y, 96, IntToStr(L.Bytes), 10, InkColor);
          TextAt(D, AR[0, 0] + 312, Y, 80, FormatFloat('0.00', L.PsnrYuv), 10,
            Accent);
        end
      else
          TextAt(D, AR[0, 0] + 220, Y, 180,
            IfThen(FRunning, 'working', 'not measured'), 9, MutedColor);
      Y := Y + H;
    end;

  { What a bigger frame costs: the slowest lane still has to beat 25 fps to
    keep up with playback, and every frame held in memory is 4 bytes a pixel. }
  SlowFps := 0;
  for I := 0 to PB_LANES - 1 do
      if FReady[I] and FLanes[I].Ok then
        begin
          IFps := Fps_Of(FLanes[I].EncodeMs);
          if (SlowFps = 0) or (IFps < SlowFps) then
              SlowFps := IFps;
        end;
  Held := Int64(PB_LANES) * PB_FRAMES * FSourceW * FSourceH * 4;
  { An index that does not add up to the stream length is a wrong index, and a
    wrong byte curve is worse than none: say so instead of drawing it. }
  IndexOk := True;
  for I := 0 to PB_LANES - 1 do
      if FReady[I] and (not FLanes[I].AuOk) then
          IndexOk := False;
  if not IndexOk then
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 58, AR[1, 0] - AR[0, 0] - 32,
        'access unit index does not add up - bytes hidden', 9,
        C(1.0, 0.55, 0.60, 1.0))
  else if SlowFps > 0 then
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 58, AR[1, 0] - AR[0, 0] - 32,
        Format('slowest encode %d fps = x%.1f real time   /   %d MB held', [SlowFps,
        SlowFps / PB_FPS, Held div (1024 * 1024)]), 9, C(0.62, 0.72, 0.82, 1.0))
  else
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 58, AR[1, 0] - AR[0, 0] - 32,
        Format('%d x %d, %d frames, nothing held yet', [FSourceW, FSourceH,
        PB_FRAMES]), 9, MutedColor);

  TextAt(D, AR[0, 0] + 16, AR[1, 1] - 44, AR[1, 0] - AR[0, 0] - 32,
    'every PSNR is measured on the decoder''s own yuv420p planes', 9,
    C(0.34, 0.40, 0.48, 1.0));
  TextAt(D, AR[0, 0] + 16, AR[1, 1] - 30, AR[1, 0] - AR[0, 0] - 32,
    'space play/pause   arrows step   m view   s png', 9, MutedColor);
end;

{ ------------------------------ the worker -------------------------------- }

constructor TPlayWorker.Create(const AScene: TPlayScene);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FScene := AScene;
end;

procedure TPlayWorker.Stage_Relay(const AText: string; const ANo,
  ATotal: Integer);
var
  Relay: TThreadProcedure;
begin
  Relay :=
    procedure
    begin
      FScene.Stage_Notice(AText, ANo, ATotal);
    end;
  TThread.Synchronize(nil, Relay);
end;

{ The lane is handed over while this thread is parked in Synchronize, so the
  page can copy pictures out of the lab without any locking. }
procedure TPlayWorker.Lane_Relay(const AIndex: Integer; ALab: TPlayLab);
var
  Relay: TThreadProcedure;
begin
  { The anonymous method is bound to a local first: dcc64 refuses this
    particular inline form in this unit (E2250), and a named variable is the
    same closure with a name the compiler accepts. }
  Relay :=
    procedure
    begin
      FScene.Lane_Ready(AIndex, ALab);
    end;
  TThread.Synchronize(nil, Relay);
end;

procedure TPlayWorker.Execute;
var
  SW: TStopwatch;
  Err: string;
  Done: TThreadProcedure;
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
        FLabRef := TPlayLab.Create(FScene.FWorkDir);
        FLabRef.Set_Size(FWantW, FWantH);
        FLabRef.QP := FScene.FQpValue;
        FLabRef.On_Stage := Stage_Relay;
        FLabRef.On_Lane := Lane_Relay;
        FLabRef.Run;
      end;
  except
    on E: Exception do
        Err := E.ClassName + ': ' + E.Message;
  end;

  Done :=
    procedure
    begin
      FScene.Run_Done(SW.ElapsedMilliseconds, Err);
    end;
  TThread.Synchronize(nil, Done);

  { The lab belongs to this thread: the page only ever held copies.  Freeing it
    here, after the last Synchronize has returned, is what keeps the paint
    thread from ever waiting on this thread. }
  if FLabRef <> nil then
      FreeAndNil(FLabRef);
  FreeOnTerminate := True;
end;

function TPlayWorker.Cancel_Requested: Boolean;
begin
  Result := False;
  if FLabRef <> nil then
    begin
      FLabRef.Request_Cancel;
      Result := True;
    end;
end;

{ --------------------------- the interactive page -------------------------- }

procedure TPlayScene.Set_Auto(const AValue: Boolean);
begin
  FAutoMode := AValue;
end;

procedure TPlayScene.Stage_Notice(const AText: string; const ANo,
  ATotal: Integer);
begin
  FStage := AText;
  FStageNo := ANo;
  FStageTotal := ATotal;
  FTraceText := 'stage ' + AText;
end;

procedure TPlayScene.Lane_Ready(const AIndex: Integer; ALab: TPlayLab);
var
  N: Integer;
  First: Boolean;
begin
  if (AIndex < 0) or (AIndex >= PB_LANES) or (ALab = nil) then
      Exit;
  FLanes[AIndex] := ALab.Lane(AIndex);
  First := Ready_Count = 0;
  { The pictures that just landed define the geometry everything else draws
    against, so take it from the lab rather than from what was requested. }
  if (ALab.Width <> FSourceW) or (ALab.Height <> FSourceH) then
    begin
      FSourceW := ALab.Width;
      FSourceH := ALab.Height;
      FSrcBuilt := False;
      FDiffKey := -1;
    end;
  for N := 0 to PB_FRAMES - 1 do
    begin
      FPn[AIndex, N] := ALab.Frame_Psnr(AIndex, N);
      if ALab.Frame(AIndex, N) <> nil then
          FDec[AIndex, N].Assign(ALab.Frame(AIndex, N));
    end;
  FReady[AIndex] := FLanes[AIndex].Ok and (FLanes[AIndex].Decoded > 0);
  FTraceText := Format('lane %d ready ok=%s frames=%d',
    [AIndex, BoolToStr(FLanes[AIndex].Ok, True), FLanes[AIndex].Decoded]);

  { The first lane that lands becomes the picture: a playback lab that sits
    still until the slowest encoder finishes is not playback. }
  if First and FReady[AIndex] then
    begin
      FA := AIndex;
      if FB = AIndex then
          FB := (AIndex + 1) mod PB_LANES;
      FPos := 0;
      FPlaying := True;
      FLastMs := 0;
      FBlinkMs := 0;
    end;
end;

procedure TPlayScene.Lane_Direct(const AIndex: Integer; ALab: TPlayLab);
begin
  Lane_Ready(AIndex, ALab);
end;

procedure TPlayScene.Run_Blocking;
var
  Lab: TPlayLab;
  SW: TStopwatch;
  I: Integer;
  View, S: string;
begin
  if Ready_Count = PB_LANES then
      Exit;
  FRunning := True;
  FStageTotal := PB_LANES + 2;
  SW := TStopwatch.StartNew;
  Lab := TPlayLab.Create(FWorkDir);
  try
    Lab.Set_Size(FWantW, FWantH);
    Lab.QP := FQpValue;
    Lab.On_Stage := Stage_Notice;
    Lab.On_Lane := Lane_Direct;
    Lab.Run;
    FPlaying := False;
    FPos := Min(24, PB_FRAMES - 1);

    { An unattended run has to be able to name the view and the seats it wants,
      otherwise every still is the same single lane frame. }
    S := Command_Value('--a');
    if S <> '' then
        FA := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FA)));
    S := Command_Value('--b');
    if S <> '' then
        FB := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FB)));
    S := Command_Value('--c');
    if S <> '' then
        FC := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FC)));
    S := Command_Value('--frame');
    if S <> '' then
        FPos := Max(0, Min(PB_FRAMES - 1, StrToFloatDef(S, FPos)));
    View := UpperCase(Trim(Command_Value('--view')));
    if View <> '' then
        for I := 0 to MODE_TRI do
            if View = MODE_NAME[I] then
                Set_Mode(I);
    S := Command_Value('--split');
    if S <> '' then
        FSplit := Max(0.05, Min(0.95, StrToFloatDef(S, FSplit)));
    S := Command_Value('--split2');
    if S <> '' then
        FSplit2 := Max(0.05, Min(0.95, StrToFloatDef(S, FSplit2)));

    Run_Done(SW.ElapsedMilliseconds, '');
  finally
    Lab.Free;
  end;
end;

procedure TPlayScene.Run_Done(const AMs: Int64; const AErr: string);
begin
  FRunning := False;
  FBuildMs := AMs;
  if AErr <> '' then
      FLoadError := AErr;
  if AErr <> '' then
      FStatus := 'failed: ' + AErr
  else if Ready_Count = 0 then
      FStatus := 'nothing could be decoded - see the lane cards'
  else if Ready_Count < PB_LANES then
      FStatus := Format('stopped - %d of %d lanes are playable', [Ready_Count,
        PB_LANES])
  else
      FStatus := Format('four lanes in %.1f s - all frames kept in memory',
        [AMs / 1000]);
  FTraceText := Format('run_finish lanes=%d/%d status=%s', [Ready_Count,
    PB_LANES, FStatus]);
  { Detach only: the worker frees itself and its lab once Execute returns. }
  FWorker := nil;
end;

procedure TPlayScene.Start_Run;
var
  I, N: Integer;
begin
  if FRunning then
      Exit;
  FLoadError := '';
  FStatus := '';
  for I := 0 to PB_LANES - 1 do
    begin
      FReady[I] := False;
      if FDec[I, 0] <> nil then
          for N := 0 to PB_FRAMES - 1 do
              FPn[I, N] := 0;
    end;
  FKeyA := -1;
  FKeyB := -1;
  FKeyD := -1;
  FDiffKey := -1;
  FPlaying := False;
  FPos := 0;
  FStage := 'starting';
  FStageNo := 0;
  FStageTotal := PB_LANES + 2;
  FTraceText := Format('run_start qp=%d', [FQpValue]);
  FRunning := True;
  FWorker := TPlayWorker.Create(Self);
  FWorker.FWantW := FWantW;
  FWorker.FWantH := FWantH;
  FWorker.Start;
end;

procedure TPlayScene.Stop_Run;
begin
  if (not FRunning) or (FWorker = nil) then
    begin
      FPlaying := False;
      Exit;
    end;
  if FWorker.Cancel_Requested then
      FStatus := 'stopping after the lane in flight';
  FTraceText := 'cancel_requested';
end;

procedure TPlayScene.Play_Pause;
begin
  if Ready_Count = 0 then
      Exit;
  if not FReady[FA] then
      Exit;
  if FPlaying then
      FPlaying := False
  else
    begin
      if FPos >= PB_FRAMES - 1 then
          FPos := 0;
      FPlaying := True;
      FLastMs := 0;
    end;
  FTraceText := Format('play=%s at %.1f', [BoolToStr(FPlaying, True), FPos]);
end;

procedure TPlayScene.Step_Frame(const ADelta: Integer);
begin
  FPlaying := False;
  FPos := Max(0, Min(PB_FRAMES - 1, Round(FPos) + ADelta));
  FTraceText := Format('step to %d', [Round(FPos)]);
end;

procedure TPlayScene.Seek(const AFrame: Double);
begin
  FPos := Max(0, Min(PB_FRAMES - 1, AFrame));
  FTraceText := Format('seek %.1f', [FPos]);
end;

procedure TPlayScene.Set_Mode(const AValue: Integer);
begin
  if (AValue < 0) or (AValue > MODE_TRI) then
      Exit;
  FMode := AValue;
  if (FMode = MODE_SPLIT) or (FMode = MODE_DIFF) or (FMode = MODE_BLINK) or
    (FMode = MODE_TRI) then
      begin
        if (FB = FA) or (FB < 0) then
            FB := (FA + 1) mod PB_LANES;
      end;
  if FMode = MODE_TRI then
    begin
      if (FC = FA) or (FC = FB) or (FC < 0) then
          FC := (FB + 1) mod PB_LANES;
      { Three equal slices the first time TRI is asked for, and never again
        after the viewer has moved a divider. }
      if (FSplit = 0.5) and (FSplit2 = 0.75) then
        begin
          FSplit := 1 / 3;
          FSplit2 := 2 / 3;
        end;
    end;
  FTraceText := 'mode ' + MODE_NAME[FMode];
end;

procedure TPlayScene.Cycle_Mode;
begin
  { Tour only walks the views that compare lanes: A alone on a screen nobody is
    touching teaches nothing. }
  if FTour then
    begin
      if (FMode < MODE_BLINK) or (FMode > MODE_TRI) then
          Set_Mode(MODE_BLINK)
      else
          Set_Mode(MODE_BLINK + ((FMode - MODE_BLINK + 1) mod
            (MODE_TRI - MODE_BLINK + 1)));
    end
  else
      Set_Mode((FMode + 1) mod (MODE_TRI + 1));
end;

procedure TPlayScene.Set_Speed(const AValue: Double);
begin
  FSpeed := AValue;
  FTraceText := Format('speed %.2f', [FSpeed]);
end;

procedure TPlayScene.Set_Size(const AW, AH: Integer);
var
  I: Integer;
begin
  if (AW = FWantW) and (AH = FWantH) then
      Exit;
  { Every frame in memory was decoded at the old size, so a new size throws the
    measurements away rather than mixing two geometries in one page. }
  if FRunning then
    begin
      FStatus := Format('size is fixed while a run is in flight (%d x %d)',
        [FSourceW, FSourceH]);
      Exit;
    end;
  FWantW := AW;
  FWantH := AH;
  FSourceW := AW;
  FSourceH := AH;
  FSrcBuilt := False;
  FKeyA := -1;
  FKeyB := -1;
  FKeyC := -1;
  FKeyD := -1;
  FKeyS := -1;
  FDiffKey := -1;
  if Ready_Count > 0 then
    begin
      for I := 0 to PB_LANES - 1 do
          FReady[I] := False;
      FPlaying := False;
      FPos := 0;
    end;
  FStatus := Format('source %d x %d selected - press RUN to re-encode', [AW, AH]);
  FTraceText := Format('size %dx%d', [AW, AH]);
end;

procedure TPlayScene.Tick;
var
  NowMs: Int64;
  Dt: Double;
begin
  Inc(FNowCounter);
  NowMs := TThread.GetTickCount;
  if FLastMs = 0 then
      FLastMs := NowMs;
  Dt := (NowMs - FLastMs) / 1000;
  FLastMs := NowMs;
  if Dt < 0 then
      Dt := 0;
  if Dt > 0.25 then
      Dt := 0.25;

  if FPlaying and FReady[FA] then
    begin
      FPos := FPos + Dt * PB_FPS * FSpeed;
      FBlinkMs := FBlinkMs + Round(Dt * 1000);
      if FPos > PB_FRAMES - 1 then
        begin
          if FLoop then
              FPos := 0
          else
            begin
              FPos := PB_FRAMES - 1;
              FPlaying := False;
            end;
        end;
    end;

  { Tour: step the view every 2.6 s, long enough to read a slice, short enough
    that a passer by sees the whole set.  It keeps running while the encoders
    still work, because the picture is already playing. }
  if FTour then
    begin
      FTourMs := FTourMs + Round(Dt * 1000);
      if FTourMs >= 2600 then
        begin
          FTourMs := 0;
          Cycle_Mode;
        end;
    end;
end;

function TPlayScene.Work_Path(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FWorkDir) + FFilePrefix + '_' + AName;
end;

function TPlayScene.Snapshot: string;
begin
  Result := Format('play=%d frame=%.1f a=%d b=%d c=%d mode=%d speed=%.2f ' +
    'split=%.2f split2=%.2f tour=%d ready=%d run=%d size=%dx%d want=%dx%d',
    [Ord(FPlaying), FPos, FA, FB, FC, FMode, FSpeed, FSplit, FSplit2,
     Ord(FTour), Ready_Count, Ord(FRunning), FSourceW, FSourceH, FWantW, FWantH]);
end;

function TPlayScene.Take_Save_Request: Boolean;
begin
  Result := FWantSave;
  FWantSave := False;
end;

procedure TPlayScene.Set_Status(const AText: string);
begin
  FStatus := AText;
end;

{ ------------------------------ input path -------------------------------- }

function TPlayScene.Mouse_Move(const X, Y: Single): Boolean;
var
  I, HotBtn, Hot: Integer;
  F: Single;

  function Inside(const Q: TDERect): Boolean;
  begin
    Result := (X >= Q[0, 0]) and (X <= Q[1, 0]) and (Y >= Q[0, 1]) and
      (Y <= Q[1, 1]);
  end;

begin
  Result := False;
  HotBtn := 0;
  if Inside(FRunRect) then HotBtn := 1
  else if Inside(FStopRect) then HotBtn := 2
  else if Inside(FPrevRect) then HotBtn := 3
  else if Inside(FPlayRect) then HotBtn := 4
  else if Inside(FNextRect) then HotBtn := 5
  else if Inside(FLoopRect) then HotBtn := 30
  else if Inside(FTourRect) then HotBtn := 31
  else
    begin
      for I := 0 to 3 do
          if Inside(FSpeedRect[I]) then
              HotBtn := 10 + I;
      for I := 0 to 5 do
          if Inside(FModeRect[I]) then
              HotBtn := 20 + I;
    end;
  if HotBtn <> FHotBtn then
    begin
      FHotBtn := HotBtn;
      Result := True;
    end;

  Hot := -1;
  for I := 0 to PB_LANES - 1 do
      if Inside(FLaneRect[I]) then
          Hot := I;
  if Hot <> FHotLane then
    begin
      FHotLane := Hot;
      Result := True;
    end;

  if FDivDrag <> 0 then
    begin
      { Leaving the viewer ends the drag: a divider only makes sense while the
        pointer is over the picture. }
      if (Y < FPicRect[0, 1] - 20) or (Y > FPicRect[1, 1] + 20) then
        begin
          FDivDrag := 0;
          Result := True;
        end
      else if (FPicRect[1, 0] > FPicRect[0, 0]) then
        begin
          F := Max(0.05, Min(0.95, (X - FPicRect[0, 0]) /
            (FPicRect[1, 0] - FPicRect[0, 0])));
          if FDivDrag = 1 then
              FSplit := F
          else
              FSplit2 := F;
          Result := True;
        end;
    end;

  if FTimeDrag then
    begin
      if (Y < FTimeRect[0, 1] - 24) or (Y > FTimeRect[1, 1] + 24) then
        begin
          FTimeDrag := False;
          Result := True;
        end
      else if (FTrackRect[1, 0] > FTrackRect[0, 0]) then
        begin
          Seek((X - FTrackRect[0, 0]) / (FTrackRect[1, 0] - FTrackRect[0, 0]) *
            PB_FRAMES - 0.5);
          FPlaying := False;
          Result := True;
        end;
    end;
end;

function TPlayScene.Mouse_Down(const X, Y: Single): Boolean;
var
  I, J: Integer;
  SplitX, SplitX2, C1, C2: Single;

  function Inside(const Q: TDERect): Boolean;
  begin
    Result := (X >= Q[0, 0]) and (X <= Q[1, 0]) and (Y >= Q[0, 1]) and
      (Y <= Q[1, 1]);
  end;

begin
  Result := True;

  { A drag that never saw its release - the mouse went up outside the window,
    or the message was lost - must not survive into the next click. }
  FDivDrag := 0;
  FTimeDrag := False;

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
  if Inside(FPrevRect) then
    begin
      Step_Frame(-1);
      Exit;
    end;
  if Inside(FPlayRect) then
    begin
      Play_Pause;
      Exit;
    end;
  if Inside(FNextRect) then
    begin
      Step_Frame(1);
      Exit;
    end;
  if Inside(FLoopRect) then
    begin
      FLoop := not FLoop;
      Exit;
    end;
  if Inside(FTourRect) then
    begin
      FTour := not FTour;
      FTourMs := 0;
      if FTour then
          Cycle_Mode;
      Exit;
    end;
  for I := 0 to 3 do
      if Inside(FSpeedRect[I]) then
        begin
          Set_Speed(SPEEDS[I]);
          Exit;
        end;
  for I := 0 to SIZE_COUNT - 1 do
      if Inside(FSizeRect[I]) then
        begin
          Set_Size(SIZE_W[I], SIZE_H[I]);
          Exit;
        end;
  for I := 0 to 5 do
      if Inside(FModeRect[I]) then
        begin
          Set_Mode(I);
          Exit;
        end;

  { Lane cards: the body picks A, the three chips fill A / B / C. }
  for I := 0 to PB_LANES - 1 do
    begin
      if Inside(FChipARect[I]) then
        begin
          if FReady[I] then
              FA := I;
          if FB = FA then
              FB := (FA + 1) mod PB_LANES;
          if FC = FA then
              FC := (FA + 2) mod PB_LANES;
          Exit;
        end;
      if Inside(FChipBRect[I]) then
        begin
          if FReady[I] then
            begin
              { Asking for a lane that already sits in A is a request to swap
                the two seats, not to show the same lane twice. }
              if I = FA then
                begin
                  J := FA;
                  FA := FB;
                  FB := J;
                  if FB = FA then
                      FB := (FA + 1) mod PB_LANES;
                end
              else
                  FB := I;
            end;
          { Picking a second lane is a request to compare it. }
          if FMode = MODE_A then
              Set_Mode(MODE_SPLIT);
          Exit;
        end;
      if Inside(FChipCRect[I]) then
        begin
          if FReady[I] then
            begin
              if I = FA then
                begin
                  if FC = FA then
                      FC := (FA + 2) mod PB_LANES
                  else
                    begin
                      J := FA;
                      FA := FC;
                      FC := J;
                    end;
                end
              else if I = FB then
                begin
                  J := FB;
                  FB := FC;
                  FC := J;
                  if FB = FA then
                      FB := (FA + 1) mod PB_LANES;
                end
              else
                  FC := I;
            end;
          { Picking a third lane is a request for the three way view. }
          if FMode <> MODE_TRI then
              Set_Mode(MODE_TRI);
          Exit;
        end;
      if Inside(FLaneRect[I]) then
        begin
          if FReady[I] then
            begin
              FA := I;
              if FB = FA then
                  FB := (FA + 1) mod PB_LANES;
              if FC = FA then
                  FC := (FA + 2) mod PB_LANES;
            end;
          Exit;
        end;
    end;

  if Inside(FPicRect) then
    begin
      if (FMode = MODE_SPLIT) then
        begin
          SplitX := FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * FSplit;
          if Abs(X - SplitX) <= 14 then
            begin
              FDivDrag := 1;
              Exit;
            end;
        end;
      if (FMode = MODE_TRI) then
        begin
          C1 := Min(FSplit, FSplit2);
          C2 := Max(FSplit, FSplit2);
          SplitX := FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * C1;
          SplitX2 := FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * C2;
          if Abs(X - SplitX) <= 12 then
            begin
              { The handle under the pointer must be the one that moves, even
                when the two dividers have been dragged past each other. }
              if FSplit <= FSplit2 then
                  FDivDrag := 1
              else
                  FDivDrag := 2;
              Exit;
            end;
          if Abs(X - SplitX2) <= 12 then
            begin
              { Same rule on the right hand handle: the seat that is drawn here
                is the larger of the two. }
              if FSplit2 >= FSplit then
                  FDivDrag := 2
              else
                  FDivDrag := 1;
              Exit;
            end;
        end;
      Play_Pause;
      Exit;
    end;

  if Inside(FTimeRect) then
    begin
      FTimeDrag := True;
      Mouse_Move(X, Y);
      Exit;
    end;

  Result := False;
end;

function TPlayScene.Mouse_Up(const X, Y: Single): Boolean;
begin
  Result := (FDivDrag <> 0) or FTimeDrag;
  FDivDrag := 0;
  FTimeDrag := False;
end;

function TPlayScene.Mouse_Wheel(const ADelta: Integer): Boolean;
begin
  Result := False;
  if ADelta = 0 then
      Exit;
  if ADelta > 0 then
      Step_Frame(-1)
  else
      Step_Frame(1);
  Result := True;
end;

function TPlayScene.Key_Down(var AKey: Word): Boolean;
var
  I: Integer;
begin
  Result := True;
  case AKey of
    vkSpace:
      Play_Pause;
    vkEscape:
      if FRunning then
          Stop_Run
      else
          FPlaying := False;
    vkReturn:
      if not FRunning then
          Start_Run;
    vkLeft, Ord('J'):
      Step_Frame(-1);
    vkRight, Ord('K'):
      Step_Frame(1);
    vkPrior:
      Step_Frame(-5);
    vkNext:
      Step_Frame(5);
    vkHome:
      Seek(0);
    vkEnd:
      Seek(PB_FRAMES - 1);
    Ord('1') .. Ord('4'):
      begin
        if FReady[AKey - Ord('1')] then
          begin
            FA := AKey - Ord('1');
            if FB = FA then
                FB := (FA + 1) mod PB_LANES;
          end;
      end;
    Ord('5') .. Ord('8'):
      begin
        if FReady[AKey - Ord('5')] then
          begin
            FB := AKey - Ord('5');
            if FMode = MODE_A then
                Set_Mode(MODE_SPLIT);
          end;
      end;
    { The C seat has no numeric row left in the single digits, so it is a letter
      and a click on the C chip; both just move the seat on, skipping the lanes
      A and B already hold so the three way view is never the same lane twice. }
    Ord('C'):
      begin
        I := (FC + 1) mod PB_LANES;
        while (I = FA) or (I = FB) do
            I := (I + 1) mod PB_LANES;
        if FReady[I] then
            FC := I;
      end;
    Ord('T'):
      begin
        FTour := not FTour;
        FTourMs := 0;
        if FTour then
            Cycle_Mode;
      end;
    Ord('X'):
      Set_Mode(MODE_TRI);
    Ord('A'):
      Set_Mode(MODE_A);
    Ord('V'):
      Set_Mode(MODE_SPLIT);
    Ord('D'):
      Set_Mode(MODE_DIFF);
    Ord('E'):
      Set_Mode(MODE_ERR);
    Ord('B'):
      Set_Mode(MODE_BLINK);
    Ord('M'):
      Cycle_Mode;
    Ord('L'):
      FLoop := not FLoop;
    { Z walks the three source sizes, so the capacity question can be asked
      without aiming at a chip. }
    Ord('Z'):
      begin
        I := 0;
        while (I < SIZE_COUNT - 1) and
          ((SIZE_W[I] <> FWantW) or (SIZE_H[I] <> FWantH)) do
            Inc(I);
        I := (I + 1) mod SIZE_COUNT;
        Set_Size(SIZE_W[I], SIZE_H[I]);
      end;
    Ord('R'):
      if not FRunning then
          Start_Run;
    Ord('S'):
      FWantSave := True;
    Ord('+'), Ord('='):
      begin
        if FSpeed < 2.0 then
            Set_Speed(IfThen(FSpeed < 0.5, 0.5, IfThen(FSpeed < 1.0, 1.0, 2.0)));
      end;
    Ord('-'), Ord('_'):
      begin
        if FSpeed > 0.25 then
            Set_Speed(IfThen(FSpeed > 1.0, 1.0, IfThen(FSpeed > 0.5, 0.5, 0.25)));
      end;
  else
    Result := False;
  end;
end;

procedure TPlayScene.Report(const ALog: TStrings);
var
  I, N: Integer;
  L: TPlayLane;
  Ok: Boolean;
  Sum, Peak: Int64;
begin
  inherited Report(ALog);
  ALog.Add(Format('pb:work_dir=%s', [FWorkDir]));
  ALog.Add(Format('pb:build_ms=%d', [FBuildMs]));
  if FLoadError <> '' then
      ALog.Add('pb:error=' + FLoadError);
  Ok := Ready_Count = PB_LANES;
  for I := 0 to PB_LANES - 1 do
    begin
      L := FLanes[I];
      ALog.Add(Format('pb:lane=%d id=%s bytes=%d encode_ms=%d decode_ms=%d ' +
        'frames=%d/%d psnr_yuv=%.2f worst=%.2f best=%.2f ready=%s ok=%s%s',
        [I, L.Id, L.Bytes, L.EncodeMs, L.DecodeMs, L.Decoded, L.Frames,
         L.PsnrYuv, L.PsnrWorst, L.PsnrBest, BoolToStr(FReady[I], True),
         BoolToStr(L.Ok, True), IfThen(L.Detail <> '', ' detail=' + L.Detail, '')]));
      if not (FReady[I] and L.Ok) then
          Ok := False;
    end;
  { The curve and the average must agree: if the mean of the per frame numbers
    is nowhere near the stream mean, one of the two is measured wrongly. }
  for I := 0 to PB_LANES - 1 do
      if FReady[I] then
          ALog.Add(Format('pb:curve_check lane=%d first=%.2f last=%.2f',
            [I, FPn[I, 0], FPn[I, PB_FRAMES - 1]]));
  { The index is arithmetic, not opinion: the per picture sizes have to add up
    to the bytes the encoder reported, or the second track is a decoration. }
  for I := 0 to PB_LANES - 1 do
      if FReady[I] then
        begin
          Sum := 0;
          Peak := 0;
          for N := 0 to PB_FRAMES - 1 do
            begin
              Inc(Sum, FLanes[I].FrameBytes[N]);
              if FLanes[I].FrameBytes[N] > Peak then
                  Peak := FLanes[I].FrameBytes[N];
            end;
          ALog.Add(Format('pb:au_check lane=%d aus=%d sum=%d file=%d match=%s ' +
            'au0=%d au1=%d au40=%d peak=%d', [I, FLanes[I].AuCount, Sum,
            FLanes[I].Bytes, BoolToStr(FLanes[I].AuOk, True),
            FLanes[I].FrameBytes[0], FLanes[I].FrameBytes[1],
            FLanes[I].FrameBytes[40], Peak]));
        end;
  { The strip's own geometry, so a screenshot probed from outside can be
    checked against what the page thinks it drew. }
  if FByteRowH > 0 then
      ALog.Add(Format('pb:byte_row row_h=%.1f bmax=%d blo=%d bdec=%.3f ' +
        'h0=%s h1=%s h40=%s',
        [FByteRowH, FByteBMax, FByteBLo, FByteBDec,
        Byte_Heights(0), Byte_Heights(1), Byte_Heights(40)]));
  if Ok then
      ALog.Add('pb:state=ok')
  else
      ALog.Add('pb:state=FAILED');
end;

{ -------------------------------- the form -------------------------------- }

function T_902_DecodePlaybackLabForm.Save_View(const APath: string): Boolean;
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

procedure T_902_DecodePlaybackLabForm.Log_Ui(const AText: string);
var
  I: Integer;
begin
  if FLog = nil then
      Exit;
  { The log is written before the lab ever exists, so this routine, not the
    lab, has to make sure the folder is there. }
  ForceDirectories(ExtractFilePath(FScene.Work_Path('ui.log')));
  FLog.Add(Format('%s %s | %s', [FormatDateTime('hh:nn:ss.zzz', Now), AText,
    FScene.Snapshot]));
  if FLog.Count > 400 then
    begin
      for I := 0 to 199 do
          FLog.Delete(0);
    end;
  FLog.SaveToFile(FScene.Work_Path('ui.log'));
end;

procedure T_902_DecodePlaybackLabForm.FormCreate(Sender: TObject);
begin
  FScene := TPlayScene.Create;
  FHost := TMotionDemoHost.Create(Self, pbScene, FScene);
  FHost.ParseCommandLine;
  FScene.Set_Auto(FHost.UsesAutomation);

  if Pos('--ui-log', LowerCase(ParamStr(0) + ' ' + ParamStr(1) + ' ' +
    ParamStr(2))) > 0 then
    begin
      FLog := TStringList.Create;
      Log_Ui('start');
    end;
end;

procedure T_902_DecodePlaybackLabForm.FormShow(Sender: TObject);
begin
  if FHost.UsesAutomation then
    begin
      Timer1.Enabled := False;
      Exit;
    end;
  { 20 ms, not 60: playback runs at 25 fps and a 60 ms timer would quantise it
    to 16.7 fps and make every scrub feel late. }
  Timer1.Interval := 20;
  Timer1.Enabled := True;
end;

procedure T_902_DecodePlaybackLabForm.FormDestroy(Sender: TObject);
begin
  FHost.Free;
  FScene.Free;
end;

procedure T_902_DecodePlaybackLabForm.pbScenePaint(Sender: TObject;
  Canvas: TCanvas);
begin
  FHost.PaintLive;
end;

procedure T_902_DecodePlaybackLabForm.pbSceneMouseMove(Sender: TObject;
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

procedure T_902_DecodePlaybackLabForm.pbSceneMouseDown(Sender: TObject;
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

procedure T_902_DecodePlaybackLabForm.pbSceneMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if FScene = nil then
      Exit;
  Log_Ui(Format('up %.0f,%.0f', [X, Y]));
  if FScene.Mouse_Up(X, Y) then
      pbScene.Repaint;
end;

procedure T_902_DecodePlaybackLabForm.FormKeyDown(Sender: TObject;
  var Key: Word; var KeyChar: Char; Shift: TShiftState);
var
  K: Word;
  Now_: Cardinal;
begin
  if FScene = nil then
      Exit;
  { FMX can deliver the same press twice, once as a virtual key and once as the
    character it produced; the duplicate is dropped by a short window. }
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
  if FScene.Take_Save_Request then
    begin
      try
        if Save_View(FScene.Work_Path('screen.png')) then
            FScene.Set_Status('saved lab_view.png')
        else
            FScene.Set_Status('could not write lab_view.png');
      except
        on E: Exception do
            FScene.Set_Status('save failed: ' + E.ClassName);
      end;
      Log_Ui('save ' + FScene.Snapshot);
    end;
  pbScene.Repaint;
end;

procedure T_902_DecodePlaybackLabForm.pbSceneMouseWheel(Sender: TObject;
  Shift: TShiftState; WheelDelta: Integer; var Handled: Boolean);
begin
  Handled := True;
  if FScene = nil then
      Exit;
  Log_Ui(Format('wheel %d', [WheelDelta]));
  if FScene.Mouse_Wheel(WheelDelta) then
      pbScene.Repaint;
end;

procedure T_902_DecodePlaybackLabForm.Timer1Timer(Sender: TObject);
var
  Changed: Boolean;
begin
  FHost.Advance;
  Changed := False;
  if FScene <> nil then
    begin
      FScene.Tick;
      if FScene.Trace_Text <> FLastTrace then
        begin
          FLastTrace := FScene.Trace_Text;
          Log_Ui('watch ' + FLastTrace);
          Changed := True;
        end;
      { Repaint at 50 Hz only while the picture is moving or the encoders are
        working.  An idle page that repaints 50 times a second burns a core to
        show the same still. }
      if FScene.Playing or FScene.Running or Changed then
          pbScene.Repaint;
    end;
end;

function T_902_DecodePlaybackLabForm.RunAutomation: Boolean;
begin
  { Measure first: a still of an empty page would prove the renderer runs and
    nothing about the codecs. }
  if FScene <> nil then
      FScene.Run_Blocking;
  Result := FHost.RunAutomation;
end;

function T_902_DecodePlaybackLabForm.GetExitCode: Integer;
begin
  if FHost <> nil then
      Result := FHost.ExitCode
  else
      Result := 1;
end;

end.








