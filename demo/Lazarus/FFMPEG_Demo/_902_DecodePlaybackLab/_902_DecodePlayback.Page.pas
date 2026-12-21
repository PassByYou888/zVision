unit _902_DecodePlayback.Page;

{
  DECODE PLAYBACK LAB - THE PAGE (demo 902, Lazarus/FPC port)
  ==========================================================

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
    compare             A, BLINK, SPLIT (draggable divider), DIFF, ERR, TRI
    speed               0.25x / 0.5x / 1x / 2x
    save                s writes the page as a png, through the renderer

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

  Port notes (FMX form -> portable page, Delphi -> Lazarus/FPC)
  -------------------------------------------------------------
  1. The form is gone.  The whole page is one TDemoScene: the host owns the
     window, the OpenGL surface and the clock, and calls Render with an engine
     it chose.  Nothing here creates a control, so the same code draws the live
     window and the automated still.
  2. The five TBitmap caches are gone with it.  The original converted every
     decoded raster into an FMX bitmap (Bind_Picture) only because its painter
     took a TBitmap; TDrawEngine.DrawPicture takes a TMRaster, so the picture is
     drawn from the raster the decoder produced.  One conversion and one cache
     per seat disappear, and every still now shows exactly the decoded pixels.
  3. Threading.  The worker is a TCompute, the project's thread class, and it
     publishes stage text through a locked event queue that the paint thread
     drains - never through Synchronize, because the paint thread must not wait
     on a worker that is waiting for the paint thread.
  4. The decoded pictures are published by direct write: the worker fills the
     page's own rasters for lane N and only then raises ready[N].  A published
     lane is never touched again, so the painter can read it without a lock.
  5. FPC 3.2.2 has no anonymous methods, so the lab callbacks are named methods
     of the worker class.
  6. The page reads its own switches (--size, --a, --b, --c, --view, --frame,
     --split, --split2) from ParamStr: the host parses only the automation
     switches and deliberately leaves the rest alone.
  7. Port addition: in automation mode the page also writes one still per view
     mode (A, BLINK, SPLIT, DIFF, ERR, TRI) after the measurement, named
     <exe>_view_<mode>.png.  The original needed one process per --view, which
     costs a full four-lane encode per screenshot; this costs a render.

  THE ORIGINAL'S ONE REPORTED-WRONG MESSAGE, FIXED HERE
  -----------------------------------------------------
  The save key wrote <exe>_screen.png and then told the viewer it had saved
  "lab_view.png".  The status line now names the file that exists.
}

{$MODE DELPHI}{$H+}
{$POINTERMATH ON}

interface

uses
  SysUtils, Classes, Math, Variants, SyncObjs,
  Z.Core, Z.MemoryRaster, Z.DrawEngine, Z.Geometry2D,
  Z.FFMPEG,
  _FFMPEG_Kit,
  _902_DecodePlayback.Lanes;

const
  TOOL_H = 56;
  { The toolbar is one row at the design size and two rows when the window is
    too narrow for one: every group is reachable at every width, and nothing is
    ever half clipped at the right edge. }
  TOOL_TWO_ROW_UNDER = 1210;
  RAIL_W = 292;
  STAT_W = 392;
  TIME_H = 70;

  { Source sizes the lab can be asked for.  The same pictures, more of them:
    320 x 240 is the series' reference, the other two are the capacity test. }
  SIZE_COUNT = 3;
  SIZE_W: array [0 .. SIZE_COUNT - 1] of Integer = (320, 400, 480);
  SIZE_H: array [0 .. SIZE_COUNT - 1] of Integer = (240, 300, 360);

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

  SPEED_COUNT = 4;
  SPEEDS: array [0 .. SPEED_COUNT - 1] of Double = (0.25, 0.5, 1.0, 2.0);
  SPEED_NAME: array [0 .. SPEED_COUNT - 1] of string = ('0.25x', '0.5x', '1x',
    '2x');

type
  TPlayScene = class;

  { One notice from the worker.  Only text and the finish state travel this way;
    the pictures themselves are published straight into the page's rasters. }
  TPlayEventKind = (pkStage, pkFinish);

  TPlayEvent = class
  public
    Kind: TPlayEventKind;
    Text: string;
    No: Integer;
    Total: Integer;
    Elapsed: Int64;
  end;

  { Builds, runs and frees the lab on its own thread.  Nothing the painter reads
    is written here except through Lane_Landed, which publishes one complete
    lane at a time and raises the ready flag last. }
  TPlayWorker = class(TCompute)
  private
    FScene: TPlayScene;
    FLabRef: TPlayLab;
    FWantW: Integer;
    FWantH: Integer;
    FStageNo: Integer;
    FStarted: Int64;
    FErr: string;
    FMs: Int64;
    { The stage text this thread is on, so a queued notice carries the sentence
      and not just a number. }
    FStage: string;
    { Set by the paint thread, obeyed by this one.  The original called
      Request_Cancel on the lab from the window thread, which mutates an object
      the worker is using; here the flag travels and the worker cancels its own
      lab from its own stage callback. }
    FCancelRequest: Boolean;
    procedure Run_All;
    procedure Post_Progress;
    procedure Post_Finish(const AOk: Boolean; const AMsg: string);
    function Elapsed_Ms: Int64;
  protected
    procedure Execute; override;
  public
    constructor Create(AScene: TPlayScene; const AW, AH: Integer);
    function Cancel_Requested: Boolean;
    procedure Stage_Sink(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Sink(const AIndex: Integer; ALab: TPlayLab);
  end;

  TPlayScene = class(TDemoScene)
  private
    FWorkDir: string;
    { Prefix of every file the page writes; see Work_Path. }
    FFilePrefix: string;
    FBuildMs: Int64;
    FLoadError: string;
    FStatus: string;
    FStage: string;
    FStageNo, FStageTotal: Integer;
    FTraceText: string;
    FQpValue: Integer;
    FWantSave: Boolean;
    { The size the next run should use, and the size the pictures in memory
      actually are (they are only equal once a run has landed). }
    FWantW, FWantH: Integer;
    FSourceW, FSourceH: Integer;
    FSrcBuilt: Boolean;

    FWorker: TPlayWorker;
    FRunning: Boolean;

    { Published by the worker, one lane at a time.  A lane is ready only when
      its pictures are on this side of the thread boundary. }
    FLanes: array [0 .. PB_LANES - 1] of TPlayLane;
    FReady: array [0 .. PB_LANES - 1] of Boolean;
    FDec: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of TMRaster;
    FPn: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of Double;
    FSrc: array [0 .. PB_FRAMES - 1] of TMRaster;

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

    { The difference map, rebuilt on demand and keyed by what it was built
      from: scrubbing repaints many times per second and the subtraction is the
      only per pixel work left. }
    FDiff: TMRaster;
    FDiffKey: Integer;

    { Geometry, laid out by the painter and hit tested by the mouse. }
    FBody, FViewRect, FTimeRect, FTrackRect, FRailRect, FStatRect,
      FPicRect: TDERect;
    FRunRect, FStopRect, FPrevRect, FPlayRect, FNextRect, FLoopRect: TDERect;
    FSpeedRect: array [0 .. SPEED_COUNT - 1] of TDERect;
    FModeRect: array [0 .. MODE_TRI] of TDERect;
    FTourRect: TDERect;
    FSizeRect: array [0 .. SIZE_COUNT - 1] of TDERect;
    FLaneRect, FChipARect, FChipBRect, FChipCRect
      : array [0 .. PB_LANES - 1] of TDERect;
    FHotBtn, FHotLane: Integer;
    { Which divider the pointer is holding: 0 none, 1 the first, 2 the second. }
    FDivDrag: Integer;
    FTimeDrag: Boolean;
    FNowCounter: Integer;
    { Last byte row layout, kept so Report can state what was drawn. }
    FByteRowH: Single;
    FByteBMax, FByteBLo: Int64;
    FByteBDec: Double;

    { Event queue from the worker, and the page's own ui.log sink. }
    FEvents: TList;
    FEventsLock: TCriticalSection;
    FUiLog: TStringList;
    FAutoRan: Boolean;

    { Automation only: a private engine so the page can write one still per
      view mode without asking the host for six processes. }
    FStillRaster: TMRaster;
    FStillText: TPortRasterText;
    FStillEng: TDrawEngine;

    function Lane_Note(const AIndex: Integer): string;
    function Lane_Foot(const AIndex: Integer): string;
    function Ready_Count: Integer;
    function Frame_Index: Integer;
    { Seat 0/1/2 is the lane currently sitting in A/B/C; the timeline asks for
      them by seat so the byte row follows the desks, not the lane numbers. }
    function Seat_Lane(const ASeat: Integer): Integer;
    function Seat_Ready(const ASeat: Integer): Boolean;
    { Keeps A, B and C three different lanes after anything moves a seat.  The
      original fixed the seats one pair at a time, which lets B and C collide
      whenever A is moved onto one of them; one pass over all three cannot. }
    procedure Fix_Seats;
    function Byte_Heights(const AFrame: Integer): string;
    function Bpp_Text(const AL: TPlayLane): string;
    procedure Ensure_Source;
    function Diff_Raster(const AMode: Integer): TMRaster;
    function Frame_Psnr_At(const AIndex, AFrame: Integer): Double;

    procedure Draw_Toolbar(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Rail(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Viewer(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Timeline(D: TDrawEngine; const AR: TDERect);
    procedure Draw_Stats(D: TDrawEngine; const AR: TDERect);
    { The page itself, with no housekeeping: Render wraps this with the worker
      drain and the automation entry, and the still writer calls it per view
      mode without either. }
    procedure Draw_Page(D: TDrawEngine; const Ctx: TDemoContext);
    { How many toolbar rows this width needs. }
    function Toolbar_Rows(const AWidth: Single): Integer;
    { Frees a worker that has finished, on the paint thread and outside any of
      its callbacks. }
    procedure Recover_Worker;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Report(const ALog: TStrings); override;
    procedure Tick; override;
    function MouseMove(const X, Y: Single): Boolean; override;
    function MouseDown(const X, Y: Single): Boolean; override;
    function MouseUp(const X, Y: Single): Boolean; override;
    function MouseWheel(const ADelta: Integer): Boolean; override;
    function KeyDown(var AKey: Word): Boolean; override;
    function Snapshot: string; override;
    function TakeSaveRequest: Boolean; override;
    procedure LogUi(const AText: string); override;

    procedure Start_Run;
    procedure Stop_Run;
    procedure Play_Pause;
    procedure Step_Frame(const ADelta: Integer);
    procedure Seek(const AFrame: Double);
    procedure Set_Mode(const AValue: Integer);
    procedure Cycle_Mode;
    procedure Set_Speed(const AValue: Double);
    procedure Set_Size(const AW, AH: Integer);
    function Work_Path(const AName: string): string;
    procedure Set_Status(const AText: string);

    { Called from the worker thread: stage text is queued, a finished lane is
      published in place. }
    procedure Stage_Notice(const AText: string; const ANo, ATotal: Integer);
    procedure Lane_Landed(const AIndex: Integer; ALab: TPlayLab);
    procedure Run_Done(const AMs: Int64; const AErr: string);
    procedure Post_Event(AEvent: TPlayEvent);
    procedure Drain_Events;

    { The unattended path: measure on this thread, then let the report and the
      stills be produced from real numbers instead of a blank page. }
    procedure Run_Blocking;
    procedure Save_Mode_Stills;

    property Playing: Boolean read FPlaying;
    property Running: Boolean read FRunning;
    property SourceW: Integer read FSourceW;
    property SourceH: Integer read FSourceH;
    property Mode: Integer read FMode;
  end;

function Lane_Accent(const AIndex: Integer): TDEColor;
function Byte_Tint(const AIndex: Integer): TDEColor;
function Lane_Title_Of(const AIndex: Integer): string;

{ ------------------------------ small helpers ----------------------------- }

{ String, integer and float forms of "choose one of two".  Written out rather
  than taken from Math/StrUtils because FPC keeps IfThen for numbers in Math and
  for strings in StrUtils, and the two overloads are a portability trap. }
function If_S(const ATest: Boolean; const AYes, ANo: string): string;
function If_I(const ATest: Boolean; const AYes, ANo: Integer): Integer;
function If_F(const ATest: Boolean; const AYes, ANo: Single): Single;

{ One rectangle as "x1,y1,x2,y2", for the report and for anything outside that
  needs to click where this page drew. }
function Rect_Text(const R: TDERect): string;

implementation

{ ---------------------------- colour vocabulary --------------------------- }

function Lane_Accent(const AIndex: Integer): TDEColor;
begin
  case AIndex of
    0: Result := DEColor(0.235, 0.784, 0.886, 1.000);  { x264 ippp  - cyan }
    1: Result := DEColor(0.235, 0.886, 0.588, 1.000);  { z264 ippp  - green }
    2: Result := DEColor(1.000, 0.722, 0.251, 1.000);  { x264 intra - amber }
    3: Result := DEColor(0.886, 0.392, 0.549, 1.000);  { z264 intra - rose }
  else
    Result := MutedColor;
  end;
end;

function Byte_Tint(const AIndex: Integer): TDEColor;
begin
  { Same hue as the lane, pulled down to about two thirds so the byte row never
    competes with the quality row above it. }
  case AIndex of
    0: Result := DEColor(0.150, 0.480, 0.560, 1.000);
    1: Result := DEColor(0.140, 0.520, 0.360, 1.000);
    2: Result := DEColor(0.560, 0.420, 0.170, 1.000);
    3: Result := DEColor(0.520, 0.240, 0.330, 1.000);
  else
    Result := MutedColor;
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

{ Frames per second implied by a wall clock total for the whole clip. }
function Fps_Of(const AMs: Int64): Integer;
begin
  if AMs <= 0 then
      Exit(0);
  Result := Round(PB_FRAMES * 1000 / AMs);
end;

function If_S(const ATest: Boolean; const AYes, ANo: string): string;
begin
  if ATest then
      Result := AYes
  else
      Result := ANo;
end;

function If_I(const ATest: Boolean; const AYes, ANo: Integer): Integer;
begin
  if ATest then
      Result := AYes
  else
      Result := ANo;
end;

function If_F(const ATest: Boolean; const AYes, ANo: Single): Single;
begin
  if ATest then
      Result := AYes
  else
      Result := ANo;
end;

function Rect_Text(const R: TDERect): string;
begin
  Result := Format('%.0f,%.0f,%.0f,%.0f', [R[0, 0], R[0, 1], R[1, 0], R[1, 1]]);
end;

{ Reads one page switch.  Only the "--key=value" form is accepted, and that is
  deliberate: a reader that also eats the following token is one switch away
  from swallowing the next one, which is exactly how "--ui-shot --p0=16" ended
  up writing a file named "--p0=16" in the shared host. }
function Cmd_Value(const AKey: string): string;
var
  I: Integer;
  S: string;
begin
  Result := '';
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      if (Length(S) > Length(AKey)) and
        SameText(Copy(S, 1, Length(AKey)), AKey) and
        (S[Length(AKey) + 1] = '=') then
          Result := Copy(S, Length(AKey) + 2, MaxInt);
    end;
end;

{ ------------------------------- the page -------------------------------- }

constructor TPlayScene.Create;
var
  I, N: Integer;
  M: TDemoMeta;
  S: string;
  P, Wd, Ht: Integer;
begin
  M.FileBase := '_902_DecodePlaybackLab';
  M.Title := '902  decode playback lab';
  M.Subtitle := 'four bitstreams, sixty decoded frames each: play them, scrub ' +
    'them, compare them';
  M.Description := 'The frames a decoder really produced, one quality ' +
    'measurement per frame, four lanes over one identical source.';
  inherited Create(M);
  PhaseCount := 1;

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

  FEvents := TList.Create;
  FEventsLock := TCriticalSection.Create;
  FUiLog := TStringList.Create;

  { The executable's own folder is the only work directory, and every file is
    named from the executable, so the built folder can be copied anywhere. }
  FFilePrefix := ExeBase;
  FWorkDir := Cmd_Value('--work-dir');
  if FWorkDir = '' then
      FWorkDir := ExeFolder
  else if ExtractFileDrive(FWorkDir) = '' then
      FWorkDir := IncludeTrailingPathDelimiter(ExeFolder) + FWorkDir;

  { --size=480x360 (or --size=480, height follows the 4:3 the series uses). }
  S := Trim(Cmd_Value('--size'));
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
  { A worker still running would write into rasters this destructor is about to
    free, so it is stopped and joined first.  Ask_Cancel is cooperative: the
    lane in flight finishes, which is one stream, not a whole run. }
  if FWorker <> nil then
    begin
      FWorker.Cancel_Requested;
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
  Drain_Events;
  for I := 0 to FEvents.Count - 1 do
      TPlayEvent(FEvents[I]).Free;
  FEvents.Free;
  FEventsLock.Free;
  FUiLog.Free;

  for I := 0 to PB_LANES - 1 do
    for N := 0 to PB_FRAMES - 1 do
        DisposeObject(FDec[I, N]);
  for N := 0 to PB_FRAMES - 1 do
      DisposeObject(FSrc[N]);
  DisposeObject(FDiff);
  DisposeObject(FStillEng);
  DisposeObject(FStillText);
  DisposeObject(FStillRaster);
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

function TPlayScene.Bpp_Text(const AL: TPlayLane): string;
begin
  Result := FormatFloat('0.0000',
    AL.Bytes * 8 / (FSourceW * FSourceH * PB_FRAMES));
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

procedure TPlayScene.Fix_Seats;
var
  I: Integer;
begin
  FA := Max(0, Min(PB_LANES - 1, FA));
  FB := Max(0, Min(PB_LANES - 1, FB));
  FC := Max(0, Min(PB_LANES - 1, FC));
  if FB = FA then
      FB := (FA + 1) mod PB_LANES;
  if (FC = FA) or (FC = FB) then
    begin
      { With four lanes there is always a free one, so this loop terminates;
        the guard keeps it honest if the lane count is ever reduced. }
      I := 0;
      while ((I = FA) or (I = FB)) and (I < PB_LANES - 1) do
          Inc(I);
      FC := I;
    end;
end;

{ The byte row's own heights, for the report: the page prints what it drew so a
  screenshot probed from outside can be checked against it. }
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
  S := '';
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

{ The source frames for the "error against the source" view.  Built by the page
  at the size the lanes really decoded, not at the size that was requested. }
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

{ Absolute difference in the luma domain, gained and clamped.  Cached: scrubbing
  repaints many times a second and the subtraction is the only per pixel work
  left. }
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
  Key := (Frame_Index * 100) + (FA * 10) + FB + If_I(AMode = MODE_ERR, 5000, 0);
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

{ ------------------------------- the worker ------------------------------- }

constructor TPlayWorker.Create(AScene: TPlayScene; const AW, AH: Integer);
begin
  inherited Create;
  { TCompute derives from TThread and its constructor does not start the
    thread; Start does, exactly like the TThread this replaces. }
  FreeOnTerminate := False;
  FScene := AScene;
  FWantW := AW;
  FWantH := AH;
  FStageNo := 0;
  FErr := '';
  FMs := 0;
end;

function TPlayWorker.Elapsed_Ms: Int64;
begin
  Result := Now_MS - FStarted;
end;

procedure TPlayWorker.Post_Progress;
var
  E: TPlayEvent;
begin
  E := TPlayEvent.Create;
  E.Kind := pkStage;
  E.Text := FStage;
  E.No := FStageNo;
  E.Total := 1 + PB_LANES + 1;
  E.Elapsed := Elapsed_Ms;
  FScene.Post_Event(E);
end;

procedure TPlayWorker.Post_Finish(const AOk: Boolean; const AMsg: string);
var
  E: TPlayEvent;
begin
  E := TPlayEvent.Create;
  E.Kind := pkFinish;
  E.No := If_I(AOk, 1, 0);
  E.Total := 0;
  E.Text := AMsg;
  E.Elapsed := FMs;
  FScene.Post_Event(E);
end;

procedure TPlayWorker.Stage_Sink(const AText: string; const ANo, ATotal: Integer);
begin
  { Called from the lab, which runs on this thread: no lock, no queue of its
    own, the notice is copied and forwarded.  This is also the only place the
    lab is asked to stop, because this is the thread that owns it. }
  FStageNo := ANo;
  FStage := AText;
  Post_Progress;
  if FCancelRequest and (FLabRef <> nil) then
      FLabRef.Request_Cancel;
end;

procedure TPlayWorker.Lane_Sink(const AIndex: Integer; ALab: TPlayLab);
begin
  { The page copies the pictures here, while this thread is still inside the
    lab's Run: the lab is not touched again for this lane afterwards. }
  FScene.Lane_Landed(AIndex, ALab);
end;

procedure TPlayWorker.Run_All;
begin
  FStarted := Now_MS;
  FErr := '';
  try
      if not Load_ffmpeg('') then
        begin
          FErr := 'ffmpeg libraries not found next to the executable';
          FMs := Elapsed_Ms;
          Post_Finish(False, FErr);
          Exit;
        end;
      FLabRef := TPlayLab.Create(FScene.FWorkDir);
      try
          FLabRef.Set_Size(FWantW, FWantH);
          FLabRef.QP := PB_QP;
          { Both callbacks are bound to this thread: On_Stage queues text,
            On_Lane publishes a whole lane. }
          FLabRef.On_Stage := Stage_Sink;
          FLabRef.On_Lane := Lane_Sink;
          FLabRef.Run;
      finally
        FLabRef.Free;
        FLabRef := nil;
      end;
      FMs := Elapsed_Ms;
      Post_Finish(True, '');
    except
      on E: Exception do
        begin
          FMs := Elapsed_Ms;
          FErr := E.ClassName + ': ' + E.Message;
          Post_Finish(False, FErr);
        end;
    end;
end;

procedure TPlayWorker.Execute;
begin
  { TCompute's own Execute is a task pool loop; overriding it here is the same
    thing TThread's was: run this one job and finish, so WaitFor returns when
    the measurement is over. }
  Run_All;
end;

function TPlayWorker.Cancel_Requested: Boolean;
begin
  { Only the flag is set here.  The worker reads it in its own stage callback
    and cancels its own lab, so no thread ever mutates an object another thread
    is using. }
  FCancelRequest := True;
  Result := True;
end;

{ ------------------------------- rendering -------------------------------- }

function TPlayScene.Toolbar_Rows(const AWidth: Single): Integer;
begin
  { The one row needs about 1 100 px of buttons plus 120 px of status text; below
    that the second row is cheaper than clipping a control. }
  if AWidth < TOOL_TWO_ROW_UNDER then
      Result := 2
  else
      Result := 1;
end;

procedure TPlayScene.Render(D: TDrawEngine; const Ctx: TDemoContext);
begin
  { Everything the worker reported is applied here, on the paint thread, before
    anything is drawn: the page never reads a half published state. }
  Drain_Events;
  Recover_Worker;

  { Automation: measure first.  A still of an empty page would prove the
    renderer runs and nothing about the codecs. }
  if AutoMode and (not FAutoRan) then
    begin
      FAutoRan := True;
      Run_Blocking;
      Save_Mode_Stills;
    end;

  Draw_Page(D, Ctx);
end;

procedure TPlayScene.Draw_Page(D: TDrawEngine; const Ctx: TDemoContext);
var
  Body, Tool, Center, Right_, Rail: TDERect;
  Rows: Integer;
begin
  DrawHeader(D, Ctx, 'Z.FFMPEG  /  Z.H264  /  LIBX264',
    'DECODE PLAYBACK LAB',
    'every frame the decoder produced, playable, scrubbable, measurable',
    'Z.CODECS  /  PLAYBACK', 'EVERY FRAME  /  FOUR LANES');

  Body := ContentRect(Ctx);
  FBody := Body;

  Tool := RectV2(Body[0, 0], Body[0, 1], Body[1, 0], Body[0, 1] + TOOL_H);
  Rows := Toolbar_Rows(Body[1, 0] - Body[0, 0]);
  if Rows > 1 then
      Tool := RectV2(Body[0, 0], Body[0, 1], Body[1, 0],
        Body[0, 1] + TOOL_H * Rows);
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
  L, R, Mid, X: Single;
  Ink, Dim: TDEColor;
  I: Integer;
  Two: Boolean;

  procedure Btn(const Br: TDERect; const S: string; AEnabled: Boolean;
    AAccent: TDEColor; AHot: Boolean; ASelected: Boolean);
  var
    F, Txt: TDEColor;
  begin
    if ASelected then
        F := DEColor(0.10, 0.16, 0.21, 1.0)
    else if not AEnabled then
        F := DEColor(0.062, 0.075, 0.094, 1.0)
    else if AHot then
        F := DEColor(0.145, 0.175, 0.215, 1.0)
    else
        F := DEColor(0.092, 0.112, 0.140, 1.0);

    if AEnabled then
        Panel(D, Br, F, AAccent, 1)
    else
        Panel(D, Br, F, DEColor(0.22, 0.26, 0.32, 1.0), 1);

    if ASelected then
        Txt := AAccent
    else if AEnabled then
        Txt := Ink
    else
        Txt := DEColor(0.34, 0.38, 0.44, 1.0);
    TextCenter(D, Br, S, 10, Txt);

    if ASelected then
        D.FillBox(RectV2(Br[0, 0] + 2, Br[1, 1] - 3, Br[1, 0] - 2, Br[1, 1]),
          AAccent);
  end;

  { The status block: the stage in flight with a progress bar, or the result of
    the last run, or the key hints.  It goes wherever the row has room. }
  procedure Status(const AX, AY, AWd: Single);
  var
    SM: Single;
  begin
    if AWd <= 120 then
        Exit;
    SM := AY + TOOL_H * 0.5;
    if FRunning then
      begin
        TextAt(D, AX, SM - 14, AWd, FStage, 10,
          DEColor(0.86, 0.88, 0.93, 1.0));
        D.FillBox(RectV2(AX, SM + 6, AX + AWd, SM + 12),
          DEColor(0.14, 0.17, 0.21, 1.0));
        if FStageTotal > 0 then
            D.FillBox(RectV2(AX, SM + 6,
              AX + AWd * Min(1.0, FStageNo / FStageTotal), SM + 12), GreenColor);
        TextAt(D, AX, SM + 13, AWd,
          Format('%d / %d stages', [FStageNo, FStageTotal]), 8, Dim);
      end
    else if FLoadError <> '' then
        TextAt(D, AX, SM - 8, AWd, FLoadError, 10, PinkColor)
    else if FStatus <> '' then
        TextAt(D, AX, SM - 8, AWd, FStatus, 11, DEColor(0.35, 0.93, 0.61, 1.0))
    else
        TextAt(D, AX, SM - 8, AWd,
          'space plays   drag strip to scrub   m view   s saves png', 10, Dim);
  end;

begin
  Panel(D, AR, DEColor(0.040, 0.050, 0.066, 1.0),
    DEColor(0.16, 0.20, 0.26, 1.0), 1);
  D.FillBox(RectV2(AR[0, 0], AR[0, 1], AR[0, 0] + 3, AR[1, 1]), AccentColor);

  L := AR[0, 0];
  R := AR[1, 0];
  { One row at the design size, two when the window is narrower than the row:
    the transport keeps row one and the view controls take row two. }
  Two := (AR[1, 1] - AR[0, 1]) > TOOL_H * 1.5;
  Mid := AR[0, 1] + TOOL_H * 0.5;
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

  if Two then
    begin
      { Row one ends with the status line, row two starts under the first
        button: X is pushed back by the gap the group block adds below, so the
        whole group row is written once and served by either layout.  X still
        points at NEXT's left edge here, hence the 54 + 20. }
      Status(X + 74, AR[0, 1], R - 16 - (X + 74));
      Mid := AR[0, 1] + TOOL_H + TOOL_H * 0.5;
      X := L + 16 - 70;
    end;

  { Speed: four chips, the active one lit.  Speed is a view setting, so it can
    be changed before anything has been decoded. }
  X := X + 70;
  for I := 0 to SPEED_COUNT - 1 do
    begin
      FSpeedRect[I] := RectV2(X, Mid - 15, X + 54, Mid + 15);
      Btn(FSpeedRect[I], SPEED_NAME[I], True, VioletColor,
        FHotBtn = 10 + I, Abs(FSpeed - SPEEDS[I]) < 0.001);
      X := X + 60;
    end;

  { View mode: six chips.  A and SPLIT and DIFF are the working modes; TRI puts
    three lanes side by side; BLINK and ERR exist because the eye finds
    different errors than a number does. }
  X := X + 16;
  for I := 0 to MODE_TRI do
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

  { Tour walks the comparing views on a timer: a viewer who touches nothing
    still sees every mode, and an unattended screen is never stuck on one
    picture. }
  X := X + 8;
  FTourRect := RectV2(X, Mid - 15, X + 56, Mid + 15);
  Btn(FTourRect, 'TOUR', True, VioletColor, FHotBtn = 31, FTour);
  X := X + 56;

  { The status line takes whatever is left of this row. }
  if not Two then
      Status(X + 14, AR[0, 1], R - 16 - (X + 14));
end;

procedure TPlayScene.Draw_Rail(D: TDrawEngine; const AR: TDERect);
var
  I: Integer;
  R: TDERect;
  Gap, CardH, X: Single;
  Accent: TDEColor;
  L: TPlayLane;
  Txt: TDEColor;

  procedure ChipDraw(const Q: TDERect; const S: string; AOn: Boolean;
    AAccent: TDEColor; AHot: Boolean);
  var
    Stroke, T: TDEColor;
  begin
    if AOn then
      begin
        D.FillBox(Q, AAccent);
        TextCenter(D, Q, S, 9, DEColor(0.03, 0.05, 0.07, 1.0));
      end
    else
      begin
        if AHot then
            Stroke := AAccent
        else
            Stroke := DEColor(0.24, 0.29, 0.36, 1.0);
        if AHot then
            T := AAccent
        else
            T := DEColor(0.62, 0.68, 0.76, 1.0);
        D.FillBox(Q, DEColor(0.085, 0.105, 0.13, 1.0));
        D.DrawBox(Q, Stroke, 1);
        TextCenter(D, Q, S, 9, T);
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

      Panel(D, R, DEColor(0.048, 0.060, 0.078, 1.0),
        DEColor(0.17, 0.22, 0.29, 0.9), 1);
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
            Format('enc %d fps  dec %d fps',
            [Fps_Of(L.EncodeMs), Fps_Of(L.DecodeMs)]), 9, MutedColor);
        end
      else
        begin
          if FRunning then
              Txt := DEColor(0.62, 0.80, 0.92, 1.0)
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
          D.DrawBox(R, Accent, If_I(I = FA, 2, 1));

      { A lane still being encoded gets a moving bar: the card has to say "this
        is working", not "this is empty". }
      if (not FReady[I]) and FRunning then
          D.FillBox(RectV2(R[0, 0] + 14, R[1, 1] - 10,
            R[0, 0] + 14 + (R[1, 0] - R[0, 0] - 28) *
            ((FNowCounter mod 60) / 60), R[1, 1] - 7), Accent);
    end;
end;

procedure TPlayScene.Draw_Viewer(D: TDrawEngine; const AR: TDERect);
var
  SW, SH, AW, AH, Scale, DW, DH, X0, Y0, CutX, CutX2, C1, C2: Single;
  FI, Other: Integer;
  ShowB: Boolean;
  PvA, PvB, PvC: TMRaster;
  Msg: string;
  PvRect: TDERect;

  { Caption for one slice of the three way view, on its own dark chip.  A 9 pt
    coloured label directly on a bright frame disappears, and the label has to
    survive a slice dragged down to a fifth of the picture - so the caption
    drops its title, then its number, as the slice narrows. }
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
      DEColor(0.02, 0.03, 0.05, 0.74));
    TextAt(D, AL + 10, Y0 + 9, Min(W2, 208) - 6, S2, 9, Lane_Accent(ALane));
  end;

begin
  Panel(D, AR, DEColor(0.020, 0.026, 0.036, 1.0),
    DEColor(0.15, 0.19, 0.25, 1.0), 1);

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
  PvC := nil;
  if FReady[FA] and (FMode <> MODE_ERR) then
      PvA := FDec[FA, FI];
  if FReady[FA] and (FMode = MODE_ERR) then
    begin
      Ensure_Source;
      PvA := FSrc[FI];
    end;
  if ShowB and FReady[Other] and (FMode <> MODE_ERR) then
      PvB := FDec[Other, FI];
  if (FMode = MODE_TRI) and FReady[FC] then
      PvC := FDec[FC, FI];

  { Letterboxed picture area: 4:3 content in whatever rectangle is left. }
  AW := AR[1, 0] - AR[0, 0] - 24;
  AH := AR[1, 1] - AR[0, 1] - 24;
  SW := FSourceW;
  SH := FSourceH;
  Scale := Min(AW / SW, AH / SH);
  DW := SW * Scale;
  DH := SH * Scale;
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
        IntToStr(If_I(not FReady[FB], FB + 1, FC + 1)) + ' is still working';

  if Msg <> '' then
    begin
      TextCenter(D, AR, Msg, 13, MutedColor);
      D.DrawBox(FPicRect, DEColor(0.18, 0.24, 0.32, 0.8), 1);
      Exit;
    end;

  if FMode = MODE_DIFF then
    begin
      PvA := Diff_Raster(MODE_DIFF);
      PvB := nil;
      if PvA <> nil then
          D.DrawPicture(PvA, RectV2(0, 0, PvA.Width, PvA.Height), FPicRect, 1.0);
    end
  else if FMode = MODE_ERR then
    begin
      PvA := Diff_Raster(MODE_ERR);
      PvB := nil;
      if PvA <> nil then
          D.DrawPicture(PvA, RectV2(0, 0, PvA.Width, PvA.Height), FPicRect, 1.0);
    end
  else if (FMode = MODE_TRI) and (PvA <> nil) and (PvB <> nil) and
    (PvC <> nil) then
    begin
      { Three lanes, two dividers.  The dividers only decide how wide each slice
        is; the order (A, B, C) never changes, so the eye can learn the layout
        once and keep it.  Each slice is drawn from its own raster, so a slice
        moved by dragging needs no second decode and no copy. }
      CutX := X0 + DW * C1;
      CutX2 := X0 + DW * C2;
      D.DrawPicture(PvA, RectV2(0, 0, SW * C1, SH),
        RectV2(X0, Y0, CutX, Y0 + DH), 1.0);
      D.DrawPicture(PvB, RectV2(SW * C1, 0, SW * C2, SH),
        RectV2(CutX, Y0, CutX2, Y0 + DH), 1.0);
      D.DrawPicture(PvC, RectV2(SW * C2, 0, SW, SH),
        RectV2(CutX2, Y0, X0 + DW, Y0 + DH), 1.0);
      D.DrawLine(Vec2(CutX, Y0), Vec2(CutX, Y0 + DH),
        DEColor(1.0, 0.95, 0.90, 0.9), 1);
      D.DrawLine(Vec2(CutX2, Y0), Vec2(CutX2, Y0 + DH),
        DEColor(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX - 8, Y0 + DH * 0.5 - 8, CutX + 8,
        Y0 + DH * 0.5 + 8), DEColor(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX - 8, Y0 + DH * 0.5 - 8, CutX + 8,
        Y0 + DH * 0.5 + 8), DEColor(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX2 - 8, Y0 + DH * 0.5 - 8, CutX2 + 8,
        Y0 + DH * 0.5 + 8), DEColor(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX2 - 8, Y0 + DH * 0.5 - 8, CutX2 + 8,
        Y0 + DH * 0.5 + 8), DEColor(1.0, 0.95, 0.90, 0.9), 1);
    end
  else if (FMode = MODE_SPLIT) and (PvA <> nil) and (PvB <> nil) then
    begin
      CutX := X0 + DW * FSplit;
      D.DrawPicture(PvA, RectV2(0, 0, SW * FSplit, SH),
        RectV2(X0, Y0, CutX, Y0 + DH), 1.0);
      D.DrawPicture(PvB, RectV2(SW * FSplit, 0, SW, SH),
        RectV2(CutX, Y0, X0 + DW, Y0 + DH), 1.0);
      D.DrawLine(Vec2(CutX, Y0), Vec2(CutX, Y0 + DH),
        DEColor(1.0, 0.95, 0.90, 0.9), 1);
      D.FillEllipse(RectV2(CutX - 9, Y0 + DH * 0.5 - 9, CutX + 9,
        Y0 + DH * 0.5 + 9), DEColor(0.10, 0.12, 0.15, 0.9));
      D.DrawEllipse(RectV2(CutX - 9, Y0 + DH * 0.5 - 9, CutX + 9,
        Y0 + DH * 0.5 + 9), DEColor(1.0, 0.95, 0.90, 0.9), 1);
      TextAt(D, CutX - 4, Y0 + DH * 0.5 - 7, 20, '|', 10, InkColor);
    end
  else
    begin
      if PvA <> nil then
          D.DrawPicture(PvA, RectV2(0, 0, PvA.Width, PvA.Height), FPicRect, 1.0);
    end;

  D.DrawBox(FPicRect, DEColor(0.28, 0.40, 0.54, 0.9), 1);

  { Overlays: what is being shown and where the playhead is.  Both strips carry
    a scrim, because white text over a bright frame is unreadable and the
    numbers matter more than the pixel under them. }
  D.FillBox(RectV2(X0, Y0, X0 + DW, Y0 + 42), DEColor(0.02, 0.03, 0.05, 0.55));
  D.FillBox(RectV2(X0, Y0 + DH - 50, X0 + 480, Y0 + DH),
    DEColor(0.02, 0.03, 0.05, 0.62));

  { The lane chip only names one lane, so it is left out of every mode that
    shows two: the A and B labels under it already say who is who. }
  if (FMode = MODE_A) or (FMode = MODE_BLINK) then
      TextAt(D, X0 + 8, Y0 + 7, 340,
        Format('%s   %s', [Lane_Title_Of(FA),
        If_S(Key_Of(FA, FI), 'I PICTURE', 'P PICTURE')]), 10,
        DEColor(0.95, 0.97, 1.0, 1.0))
  else if FMode = MODE_TRI then
    begin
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
    10, DEColor(0.92, 0.94, 0.98, 1.0));
  if FReady[FA] then
      TextAt(D, X0 + 8, Y0 + DH - 26, 460,
        Format('PSNR YUV %.2f dB for this frame   %s', [Frame_Psnr_At(FA, FI),
        If_S(Key_Of(FA, FI), 'key', 'predicted')]), 9, Lane_Accent(FA));
  { Play state as a pill on the frame itself, so it survives a bright picture
    and never runs into the picture edge.  In TRI the top right belongs to the C
    caption, so the pill drops to the bottom right there. }
  if FMode = MODE_TRI then
      PvRect := RectV2(X0 + DW - 80, Y0 + DH - 26, X0 + DW - 6, Y0 + DH - 7)
  else
      PvRect := RectV2(X0 + DW - 80, Y0 + 6, X0 + DW - 6, Y0 + 25);
  D.FillBox(PvRect, DEColor(0.02, 0.03, 0.05, 0.66));
  if FPlaying then
    begin
      D.DrawBox(PvRect, DEColor(0.35, 0.93, 0.61, 0.8), 1);
      TextCenter(D, PvRect, 'PLAYING', 8, DEColor(0.45, 0.96, 0.68, 1.0));
    end
  else
    begin
      D.DrawBox(PvRect, DEColor(0.45, 0.50, 0.58, 0.8), 1);
      TextCenter(D, PvRect, 'PAUSED', 8, DEColor(0.72, 0.76, 0.82, 1.0));
    end;
end;

procedure TPlayScene.Draw_Timeline(D: TDrawEngine; const AR: TDERect);
var
  I, N, LN: Integer;
  Track: TDERect;
  VMin, VMax, V, Y, BarW, X, PH, FX, Sub: Single;
  H, PS0, PS1, BY0, BY1, H2: Single;
  BMax, BLo: Int64;
  BDec: Double;
  P: Double;
  Accent: TDEColor;
begin
  Panel(D, AR, DEColor(0.036, 0.046, 0.060, 1.0),
    DEColor(0.16, 0.20, 0.26, 1.0), 1);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 8, 150, 'QUALITY TRACK', 9, MutedColor);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 24, 160,
    If_S(Ready_Count > 0, 'PSNR YUV / frame', 'no lane yet'), 9, MutedColor);
  TextAt(D, AR[0, 0] + 14, AR[0, 1] + 40, 170,
    If_S(Ready_Count > 0, 'bytes / frame, log', 'press RUN'), 9,
    DEColor(0.30, 0.38, 0.46, 1.0));

  Track := RectV2(AR[0, 0] + 150, AR[0, 1] + 8, AR[1, 0] - 44, AR[1, 1] - 8);
  FTrackRect := Track;
  D.FillBox(Track, DEColor(0.026, 0.032, 0.042, 1.0));

  if (Ready_Count = 0) or (not FReady[FA]) then
    begin
      TextCenter(D, Track, 'the track fills as soon as a lane is decoded', 10,
        DEColor(0.32, 0.38, 0.46, 1.0));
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
    DEColor(0.13, 0.16, 0.21, 1.0));

  { The byte row carries every seat that is on screen, not just A: the three
    numbers are the whole point of the three way view, so they get three
    sub-columns in the same sixty slots and keep their lane colour, darkened so
    the row still reads as the calmer of the two. }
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
            DEColor(0.92, 0.95, 1.0, 0.9));
    end;

  { Scale labels live in their own column so the bars never run over them. }
  TextAt(D, Track[1, 0] + 6, PS0 - 1, 40, FormatFloat('0', VMax), 8,
    DEColor(0.42, 0.50, 0.60, 1.0));
  TextAt(D, Track[1, 0] + 6, PS1 - 11, 40, FormatFloat('0', VMin), 8,
    DEColor(0.42, 0.50, 0.60, 1.0));
  TextAt(D, Track[1, 0] + 6, BY1 - 11, 40, FormatFloat('0', BMax / 1024) + 'k', 8,
    DEColor(0.34, 0.44, 0.58, 1.0));

  { Playhead. }
  PH := Track[0, 0] + (Track[1, 0] - Track[0, 0]) * (FPos + 0.5) / PB_FRAMES;
  PH := Max(Track[0, 0], Min(Track[1, 0], PH));
  D.FillBox(RectV2(PH - 1, Track[0, 1], PH + 1, Track[1, 1]),
    DEColor(1.0, 0.42, 0.55, 1.0));
  D.FillEllipse(RectV2(PH - 4, Track[0, 1] - 4, PH + 4, Track[0, 1] + 4),
    DEColor(1.0, 0.42, 0.55, 1.0));

  FX := PH;
  if FX < Track[0, 0] + 30 then
      FX := Track[0, 0] + 30;
  if FX > Track[1, 0] - 60 then
      FX := Track[1, 0] - 60;
  { The frame number used to be naked text over the bars and read like a data
    label.  It gets its own plate now, so it is a cursor readout and nothing
    else. }
  D.FillBox(RectV2(FX - 31, Track[0, 1] + 3, FX + 29, Track[0, 1] + 16),
    DEColor(0.05, 0.06, 0.08, 0.88));
  TextAt(D, FX - 30, Track[0, 1] + 4, 60, IntToStr(Frame_Index), 9,
    DEColor(1.0, 0.72, 0.78, 1.0));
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
  Panel(D, AR, DEColor(0.036, 0.046, 0.060, 1.0),
    DEColor(0.16, 0.20, 0.26, 1.0), 1);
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
            DEColor(0.03, 0.05, 0.07, 1.0));
        end
      else
        begin
          { A size cannot change mid run, so the chips read as disabled while
            the worker is busy rather than accepting a click and ignoring it. }
          if FRunning then
            begin
              Head := DEColor(0.16, 0.19, 0.23, 1.0);
              Txt := DEColor(0.34, 0.38, 0.44, 1.0);
            end
          else
            begin
              Head := DEColor(0.24, 0.29, 0.36, 1.0);
              Txt := DEColor(0.62, 0.68, 0.76, 1.0);
            end;
          D.FillBox(FSizeRect[I], DEColor(0.085, 0.105, 0.13, 1.0));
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
        Format('%s   %s', [If_S(Key_Of(FA, FI), 'key picture', 'predicted'),
        If_S(FLanes[FA].FrameBytes[FI] > 0,
        IntToStr(FLanes[FA].FrameBytes[FI]) + ' B this frame',
        'bytes not indexed')]), 9, MutedColor);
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
        9, DEColor(0.72, 0.78, 0.86, 1.0));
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
    DEColor(0.16, 0.20, 0.25, 1.0), 1);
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
          Txt := DEColor(0.30, 0.36, 0.44, 1.0);
      TextAt(D, AR[0, 0] + 16, Y, 200, Lane_Title_Of(I), 10, Txt);
      if FReady[I] and L.Ok then
        begin
          TextAt(D, AR[0, 0] + 220, Y, 96, IntToStr(L.Bytes), 10, InkColor);
          TextAt(D, AR[0, 0] + 312, Y, 80, FormatFloat('0.00', L.PsnrYuv), 10,
            Accent);
        end
      else
          TextAt(D, AR[0, 0] + 220, Y, 180,
            If_S(FRunning, 'working', 'not measured'), 9, MutedColor);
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
        DEColor(1.0, 0.55, 0.60, 1.0))
  else if SlowFps > 0 then
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 58, AR[1, 0] - AR[0, 0] - 32,
        Format('slowest encode %d fps = x%.1f real time   /   %d MB held',
        [SlowFps, SlowFps / PB_FPS, Held div (1024 * 1024)]), 9,
        DEColor(0.62, 0.72, 0.82, 1.0))
  else
      TextAt(D, AR[0, 0] + 16, AR[1, 1] - 58, AR[1, 0] - AR[0, 0] - 32,
        Format('%d x %d, %d frames, nothing held yet', [FSourceW, FSourceH,
        PB_FRAMES]), 9, MutedColor);

  TextAt(D, AR[0, 0] + 16, AR[1, 1] - 44, AR[1, 0] - AR[0, 0] - 32,
    'every PSNR is measured on the decoder''s own yuv420p planes', 9,
    DEColor(0.34, 0.40, 0.48, 1.0));
  TextAt(D, AR[0, 0] + 16, AR[1, 1] - 30, AR[1, 0] - AR[0, 0] - 32,
    'space play/pause   arrows step   m view   s png', 9, MutedColor);
end;

{ --------------------------- run control ----------------------------- }

procedure TPlayScene.Stage_Notice(const AText: string; const ANo,
  ATotal: Integer);
begin
  FStage := AText;
  FStageNo := ANo;
  FStageTotal := ATotal;
  FTraceText := 'stage ' + AText;
end;

{ Called from the worker thread.  The pictures are copied here, while the lab is
  still inside its own Run and will not touch this lane again; the ready flag is
  raised last, so the painter sees either nothing or a complete lane. }
procedure TPlayScene.Lane_Landed(const AIndex: Integer; ALab: TPlayLab);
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
  FTraceText := Format('lane %d ready ok=%s frames=%d',
    [AIndex, BoolToStr(FLanes[AIndex].Ok, True), FLanes[AIndex].Decoded]);

  { The first lane that lands becomes the picture: a playback lab that sits
    still until the slowest encoder finishes is not playback. }
  if First and FLanes[AIndex].Ok and (FLanes[AIndex].Decoded > 0) then
    begin
      FA := AIndex;
      Fix_Seats;
      FPos := 0;
      FPlaying := True;
      FLastMs := 0;
      FBlinkMs := 0;
    end;
  FReady[AIndex] := FLanes[AIndex].Ok and (FLanes[AIndex].Decoded > 0);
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
      FStatus := Format('stopped - %d of %d lanes are playable',
        [Ready_Count, PB_LANES])
  else
      FStatus := Format('four lanes in %.1f s - all frames kept in memory',
        [AMs / 1000]);
  FTraceText := Format('run_finish lanes=%d/%d status=%s',
    [Ready_Count, PB_LANES, FStatus]);
end;

procedure TPlayScene.Post_Event(AEvent: TPlayEvent);
begin
  FEventsLock.Acquire;
  try
      FEvents.Add(AEvent);
  finally
      FEventsLock.Release;
  end;
end;

procedure TPlayScene.Drain_Events;
var
  Batch: TList;
  I: Integer;
  E: TPlayEvent;
begin
  if FEvents.Count = 0 then
      Exit;
  { Swap the whole queue out under the lock, then apply it without holding the
    lock: a page method called here may allocate, log or free rasters. }
  Batch := TList.Create;
  try
      FEventsLock.Acquire;
      try
        for I := 0 to FEvents.Count - 1 do
            Batch.Add(FEvents[I]);
        FEvents.Clear;
      finally
        FEventsLock.Release;
      end;
      for I := 0 to Batch.Count - 1 do
        begin
          E := TPlayEvent(Batch[I]);
          case E.Kind of
            pkStage:
              Stage_Notice(E.Text, E.No, E.Total);
            pkFinish:
              if E.No = 1 then
                  Run_Done(E.Elapsed, '')
              else
                  Run_Done(E.Elapsed, E.Text);
          end;
          E.Free;
        end;
  finally
    Batch.Free;
  end;
end;

procedure TPlayScene.Recover_Worker;
begin
  if (FWorker <> nil) and (not FRunning) then
    begin
      { The worker never waits for the paint thread, so this join cannot
        deadlock; it returns as soon as the worker's Execute has finished. }
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
end;

procedure TPlayScene.Start_Run;
var
  I, N: Integer;
begin
  if FRunning then
      Exit;
  Recover_Worker;
  FLoadError := '';
  FStatus := '';
  for I := 0 to PB_LANES - 1 do
    begin
      FReady[I] := False;
      if FDec[I, 0] <> nil then
          for N := 0 to PB_FRAMES - 1 do
              FPn[I, N] := 0;
    end;
  FDiffKey := -1;
  FPlaying := False;
  FPos := 0;
  FStage := 'starting';
  FStageNo := 0;
  FStageTotal := PB_LANES + 2;
  FTraceText := Format('run_start qp=%d', [FQpValue]);
  FRunning := True;
  FWorker := TPlayWorker.Create(Self, FWantW, FWantH);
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
var
  J: Integer;
begin
  if (AValue < 0) or (AValue > MODE_TRI) then
      Exit;
  FMode := AValue;
  if FMode = MODE_TRI then
    begin
      { Three equal slices the first time TRI is asked for, and never again
        after the viewer has moved a divider. }
      if (FSplit = 0.5) and (FSplit2 = 0.75) then
        begin
          FSplit := 1 / 3;
          FSplit2 := 2 / 3;
        end;
    end;
  { Every comparing view needs its own lanes: A alone is legal, A and B the
    same lane is not. }
  if FMode <> MODE_A then
      Fix_Seats;
  { A diff map is keyed on which two lanes it was built from, and that key is
    part of the seats: changing them invalidates it. }
  FDiffKey := -1;
  J := AValue;
  FTraceText := 'mode ' + MODE_NAME[J];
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
  T: string;
begin
  Drain_Events;
  Recover_Worker;

  Inc(FNowCounter);
  NowMs := Now_MS;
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

  { The page's own decisions go into the same ui.log as the host's input
    events, so a scripted session can be read as a sequence of causes. }
  T := FTraceText;
  if T <> '' then
    begin
      FTraceText := '';
      LogUi('watch ' + T);
    end;
end;

function TPlayScene.Work_Path(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FWorkDir) + FFilePrefix + '_' + AName;
end;

function TPlayScene.Snapshot: string;
begin
  Result := Format('play=%d frame=%.1f a=%d b=%d c=%d mode=%d speed=%.2f ' +
    'split=%.2f split2=%.2f tour=%d ready=%d run=%d size=%dx%d want=%dx%d ' +
    'hot=%d hotlane=%d',
    [Ord(FPlaying), FPos, FA, FB, FC, FMode, FSpeed, FSplit, FSplit2,
     Ord(FTour), Ready_Count, Ord(FRunning), FSourceW, FSourceH, FWantW, FWantH,
     FHotBtn, FHotLane]);
end;

function TPlayScene.TakeSaveRequest: Boolean;
begin
  Result := FWantSave;
  FWantSave := False;
end;

procedure TPlayScene.Set_Status(const AText: string);
begin
  FStatus := AText;
end;

procedure TPlayScene.LogUi(const AText: string);
var
  I: Integer;
  Name: string;
begin
  if not UiLogEnabled then
      Exit;
  Name := Work_Path('ui.log');
  FUiLog.Add(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + '  ' + AText +
    '  |  ' + Snapshot);
  if FUiLog.Count > 400 then
      for I := 0 to 199 do
          FUiLog.Delete(0);
  try
      { The log is written on every event, so a session that is killed still
        leaves the last thing that happened on disk. }
      FUiLog.SaveToFile(Name);
  except
    { A demo must never die because its own log is read only. }
  end;
end;

{ ------------------------------ input path -------------------------------- }

function TPlayScene.MouseMove(const X, Y: Single): Boolean;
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
      for I := 0 to SPEED_COUNT - 1 do
          if Inside(FSpeedRect[I]) then
              HotBtn := 10 + I;
      for I := 0 to MODE_TRI do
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

function TPlayScene.MouseDown(const X, Y: Single): Boolean;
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
  for I := 0 to SPEED_COUNT - 1 do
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
  for I := 0 to MODE_TRI do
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
            begin
              FA := I;
              Fix_Seats;
            end;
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
                end
              else
                  FB := I;
              Fix_Seats;
            end;
          { Picking a second lane is a request to compare it. }
          if FMode = MODE_A then
              Set_Mode(MODE_SPLIT);
          Exit;
        end;
      if Inside(FChipCRect[I]) then
        begin
          if FReady[I] and (I <> FC) then
            begin
              { Put this lane in seat C.  If it is already in A or B the two
                swap, so a click never loses the lane that was in C. }
              if I = FA then
                begin
                  J := FA;
                  FA := FC;
                  FC := J;
                end
              else if I = FB then
                begin
                  J := FB;
                  FB := FC;
                  FC := J;
                end
              else
                  FC := I;
              Fix_Seats;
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
              Fix_Seats;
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
      MouseMove(X, Y);
      Exit;
    end;

  Result := False;
end;

function TPlayScene.MouseUp(const X, Y: Single): Boolean;
begin
  Result := (FDivDrag <> 0) or FTimeDrag;
  { A release is also the last word on where the pointer was.  A click that
    produced no move - a fast click, or a synthetic one from a script - would
    otherwise leave the playhead where the press found it. }
  if FTimeDrag and (FTrackRect[1, 0] > FTrackRect[0, 0]) and
    (X >= FTimeRect[0, 0]) and (X <= FTimeRect[1, 0]) then
      Seek((X - FTrackRect[0, 0]) / (FTrackRect[1, 0] - FTrackRect[0, 0]) *
        PB_FRAMES - 0.5);
  FDivDrag := 0;
  FTimeDrag := False;
end;

function TPlayScene.MouseWheel(const ADelta: Integer): Boolean;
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

function TPlayScene.KeyDown(var AKey: Word): Boolean;
var
  I, K: Integer;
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
        I := AKey - Ord('1');
        if (I >= 0) and (I < PB_LANES) and FReady[I] then
          begin
            FA := I;
            Fix_Seats;
          end;
      end;
    Ord('5') .. Ord('8'):
      begin
        I := AKey - Ord('5');
        if (I >= 0) and (I < PB_LANES) and FReady[I] then
          begin
            FB := I;
            Fix_Seats;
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
        K := 0;
        while ((I = FA) or (I = FB)) and (K < PB_LANES) do
          begin
            I := (I + 1) mod PB_LANES;
            Inc(K);
          end;
        if FReady[I] then
          begin
            FC := I;
            Fix_Seats;
          end;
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
            Set_Speed(If_F(FSpeed < 0.5, 0.5, If_F(FSpeed < 1.0, 1.0, 2.0)));
      end;
    Ord('-'), Ord('_'):
      begin
        if FSpeed > 0.25 then
            Set_Speed(If_F(FSpeed > 1.0, 1.0, If_F(FSpeed > 0.5, 0.5, 0.25)));
      end;
  else
    Result := False;
  end;
end;

{ ------------------------------- the report -------------------------------- }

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
         BoolToStr(L.Ok, True), If_S(L.Detail <> '', ' detail=' + L.Detail, '')]));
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
  ALog.Add(Format('pb:view mode=%s a=%d b=%d c=%d frame=%d split=%.2f ' +
    'split2=%.2f speed=%.2f loop=%s playing=%s',
    [MODE_NAME[FMode], FA, FB, FC, Frame_Index, FSplit, FSplit2, FSpeed,
     BoolToStr(FLoop, True), BoolToStr(FPlaying, True)]));
  { The geometry the page laid itself out with.  A still can then be probed at
    the exact rectangle the page believes it drew, instead of at guessed pixel
    coordinates - the difference between verifying a layout and admiring it. }
  ALog.Add(Format('pb:rect body=%.0f,%.0f,%.0f,%.0f view=%.0f,%.0f,%.0f,%.0f ' +
    'pic=%.0f,%.0f,%.0f,%.0f track=%.0f,%.0f,%.0f,%.0f rail=%.0f,%.0f',
    [FBody[0, 0], FBody[0, 1], FBody[1, 0], FBody[1, 1],
     FViewRect[0, 0], FViewRect[0, 1], FViewRect[1, 0], FViewRect[1, 1],
     FPicRect[0, 0], FPicRect[0, 1], FPicRect[1, 0], FPicRect[1, 1],
     FTrackRect[0, 0], FTrackRect[0, 1], FTrackRect[1, 0], FTrackRect[1, 1],
     FRailRect[0, 0], FRailRect[1, 0]]));
  { Where the dividers actually landed, in page pixels, for the same reason. }
  if (FMode = MODE_SPLIT) and (FPicRect[1, 0] > FPicRect[0, 0]) then
      ALog.Add(Format('pb:divider x=%.0f at=%.3f',
        [FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * FSplit, FSplit]))
  else if (FMode = MODE_TRI) and (FPicRect[1, 0] > FPicRect[0, 0]) then
      ALog.Add(Format('pb:divider x1=%.0f x2=%.0f at=%.3f/%.3f',
        [FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * Min(FSplit, FSplit2),
        FPicRect[0, 0] + (FPicRect[1, 0] - FPicRect[0, 0]) * Max(FSplit, FSplit2),
        FSplit, FSplit2]));
  { The toolbar's own hit rectangles.  A reader of the report can then click
    the buttons this page laid out, instead of the ones a reader of the source
    expected: the two differ by the widths accumulated along the row, and a
    test that guesses them tests the guess. }
  ALog.Add(Format('pb:btn run=%s stop=%s prev=%s play=%s next=%s loop=%s tour=%s',
    [Rect_Text(FRunRect), Rect_Text(FStopRect), Rect_Text(FPrevRect),
     Rect_Text(FPlayRect), Rect_Text(FNextRect), Rect_Text(FLoopRect),
     Rect_Text(FTourRect)]));
  ALog.Add('pb:chip speed=' + Rect_Text(FSpeedRect[0]) + '|' +
    Rect_Text(FSpeedRect[1]) + '|' + Rect_Text(FSpeedRect[2]) + '|' +
    Rect_Text(FSpeedRect[3]));
  ALog.Add('pb:chip mode=' + Rect_Text(FModeRect[0]) + '|' +
    Rect_Text(FModeRect[1]) + '|' + Rect_Text(FModeRect[2]) + '|' +
    Rect_Text(FModeRect[3]) + '|' + Rect_Text(FModeRect[4]) + '|' +
    Rect_Text(FModeRect[5]));
  for I := 0 to PB_LANES - 1 do
      ALog.Add(Format('pb:card lane=%d body=%s a=%s b=%s c=%s', [I,
        Rect_Text(FLaneRect[I]), Rect_Text(FChipARect[I]),
        Rect_Text(FChipBRect[I]), Rect_Text(FChipCRect[I])]));
  for I := 0 to SIZE_COUNT - 1 do
      ALog.Add(Format('pb:size chip=%d rect=%s', [I, Rect_Text(FSizeRect[I])]));
  if Ok then
      ALog.Add('pb:state=ok')
  else
      ALog.Add('pb:state=FAILED');
end;

{ --------------------------- the unattended path --------------------------- }

procedure TPlayScene.Run_Blocking;
var
  Lab: TPlayLab;
  SW: Int64;
  I: Integer;
  View, S: string;
begin
  if Ready_Count = PB_LANES then
      Exit;
  FRunning := True;
  FStageTotal := PB_LANES + 2;
  SW := Now_MS;
  Lab := TPlayLab.Create(FWorkDir);
  try
      Lab.Set_Size(FWantW, FWantH);
      Lab.QP := FQpValue;
      { Both callbacks run on this thread, so they are called directly: no
        queue, no lock, nothing to drain before the report is written. }
      Lab.On_Stage := Stage_Notice;
      Lab.On_Lane := Lane_Landed;
      Lab.Run;
      FPlaying := False;
      FPos := Min(24, PB_FRAMES - 1);

      { An unattended run has to be able to name the view and the seats it
        wants, otherwise every still is the same single lane frame. }
      S := Cmd_Value('--a');
      if S <> '' then
          FA := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FA)));
      S := Cmd_Value('--b');
      if S <> '' then
          FB := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FB)));
      S := Cmd_Value('--c');
      if S <> '' then
          FC := Max(0, Min(PB_LANES - 1, StrToIntDef(S, FC)));
      { Three switches typed by hand can name the same lane twice; the page
        still has to end up with three different seats. }
      Fix_Seats;
      S := Cmd_Value('--frame');
      if S <> '' then
          FPos := Max(0, Min(PB_FRAMES - 1, StrToFloatDef(S, FPos)));
      View := UpperCase(Trim(Cmd_Value('--view')));
      if View <> '' then
          for I := 0 to MODE_TRI do
              if View = MODE_NAME[I] then
                  Set_Mode(I);
      S := Cmd_Value('--split');
      if S <> '' then
          FSplit := Max(0.05, Min(0.95, StrToFloatDef(S, FSplit)));
      S := Cmd_Value('--split2');
      if S <> '' then
          FSplit2 := Max(0.05, Min(0.95, StrToFloatDef(S, FSplit2)));

      Run_Done(Now_MS - SW, '');
  finally
    Lab.Free;
  end;
end;

{ One still per view mode.  The measurement is the expensive part of this demo,
  so a verification pass that needs six views must not pay for six runs. }
procedure TPlayScene.Save_Mode_Stills;
var
  M, Keep: Integer;
  Ctx: TDemoContext;
  Name: string;
begin
  if Ready_Count = 0 then
      Exit;
  if FStillEng = nil then
    begin
      FStillRaster := TMRaster.Create;
      FStillRaster.SetSize(1600, 900, RColor(0, 0, 0));
      FStillText := TPortRasterText.Create;
      FStillText.SetWorkMemory(FStillRaster);
      FStillEng := TDrawEngine.Create;
      FStillEng.DrawInterface := FStillText;
      FStillEng.ViewOptions := [];
      FStillEng.SetSize;
    end;

  Ctx.Width := 1600;
  Ctx.Height := 900;
  Ctx.Time := 1;
  Ctx.SceneIndex := 0;
  Ctx.SceneCount := 1;
  Ctx.LiveActive := False;
  Ctx.LiveParam[0] := 0;
  Ctx.LiveParam[1] := 0;
  Ctx.LiveParam[2] := 0;

  Keep := FMode;
  for M := 0 to MODE_TRI do
    begin
      { Seats that make each view meaningful: TRI needs three distinct lanes,
        the comparing views need two. }
      if M = MODE_TRI then
        begin
          FA := 0;
          FB := 1;
          FC := 2;
        end
      else if M <> MODE_A then
        begin
          FA := 0;
          FB := 1;
        end;
      Set_Mode(M);
      if M = MODE_TRI then
        begin
          FSplit := 1 / 3;
          FSplit2 := 2 / 3;
        end;
      FStillEng.FillBox(RectV2(-2, -2, 1602, 902), BgColor);
      Draw_Page(FStillEng, Ctx);
      FStillEng.Flush;
      Name := Work_Path('view_' + MODE_NAME[M] + '.png');
      if SaveRasterPNG(FStillRaster, Name) then
          LogUi(Format('still %s bytes=%d', [ExtractFileName(Name),
            FileBytes(Name)]))
      else
          LogUi('still failed ' + ExtractFileName(Name));
    end;
  Set_Mode(Keep);
end;

end.
