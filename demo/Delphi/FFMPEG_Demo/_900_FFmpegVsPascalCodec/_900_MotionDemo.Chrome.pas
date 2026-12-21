unit _900_MotionDemo.Chrome;

{
  PAGE CHROME AND RASTER HELPERS FOR THE MOTION DEMO SERIES
  ========================================================

  NOTE ON OWNERSHIP
  -----------------
  This unit started life as MotionDemo.Chrome in the shared V:\Common folder,
  where several demos compiled against one copy.  Demo 900 now carries its own
  copy under its own unit name so that the demo folder alone is a complete
  project: no search path outside this folder is needed to build it, and a
  change made for one demo can never break another.  Keep the two copies in
  step only when a change is genuinely wanted in both.

  PURPOSE
  -------
  All three motion demos analyse the same synthetic footage and print the
  same kind of page, so everything they truly have in common lives here:

    * the 1600 x 900 authoring surface and the colour vocabulary,
    * the header / footer / panel / stat geometry,
    * TRasterSlot, the raster preview that converts a TMRaster into an FMX
       bitmap exactly once per rebuild,
    * BuildSceneFrame, the deterministic synthetic scene that gives the
      estimators a ground truth.

  WHY A RASTER AND NOT A CANVAS DRAWING
  -------------------------------------
  The demos study pixel data: block grids, change masks, residuals, motion
  vectors.  Those live in TMRaster / TMorphomatics, so every panel is built
  as a real raster and the page only blits the finished bitmap.  Drawing
  thousands of individual pixels through the draw engine would dominate the
  frame budget and hide the analysis cost we actually want to measure.

  THE SCENE IS DETERMINISTIC ON PURPOSE
  -------------------------------------
  BuildSceneFrame is a pure function of its arguments.  The background
  texture is sampled in (x - pan) space, so a phase change is a *pure
  translation* of that texture and the motion estimator has an exact
  ground truth it can be compared against.  The disc and the square move at
  their own speeds, which is what makes block based analysis interesting:
  one frame then contains two motion layers plus a static frame border.

  No random generator is used; the noise floor comes from a integer hash so
  two runs of the same exe are bit identical.
}

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.Math,
  System.Math.Vectors,
  FMX.Graphics,
  Z.Core,
  Z.Geometry2D,
  Z.MemoryRaster,
  Z.DrawEngine,
  Z.DrawEngine.FMX;

const
  { Authoring resolution.  Automated captures are always produced at this
    size, so a PNG from the automation path is pixel comparable with a PNG
    from the interactive path. }
  DEMO_WIDTH = 1600;
  DEMO_HEIGHT = 900;

  { Frame size used by every motion demo.  320 x 240 keeps the numbers
    readable: at a 16 pixel block edge the grid is exactly 20 x 15, and a
    full analysis pass stays in the low milliseconds. }
  FRAME_W = 320;
  FRAME_H = 240;

  { Phase cadence of the live animation, in seconds.  The automation path
    uses the same value so frame N of a capture and the live frame at
    0.90 * N show the same data. }
  PHASE_PERIOD = 0.90;

type
  { One scene descriptor, kept verbatim from the existing demo suite so the
    ports stay comparable with their originals. }
  TDemoMeta = record
    FileBase: string;
    Title: string;
    Subtitle: string;
    Description: string;
  end;

  { A live parameter exposed by a scene. }
  TDemoLiveParam = record
    Name: string;
    Min: Single;
    Max: Single;
    Default: Single;
    Suffix: string;
  end;

  { Everything a scene needs for one frame.  There is no output target in
    here: a demo writes its files through the host, never through the scene. }
  TDemoContext = record
    Width: Integer;
    Height: Integer;
    Time: Double;
    SceneIndex: Integer;
    SceneCount: Integer;
    LiveParam: array [0 .. 2] of Single;
    LiveActive: Boolean;
  end;

  { Base class for a portable scene.  A concrete scene builds its analysis
    when the phase changes and paints the cached result on every frame. }
  TDemoScene = class
  public
    Meta: TDemoMeta;
    LiveParamCount: Integer;
    LiveParams: array [0 .. 2] of TDemoLiveParam;
    { Number of distinct analysis states the live clock cycles through. }
    PhaseCount: Integer;
    constructor Create(const AMeta: TDemoMeta);
    procedure SetLiveParamSpec(AIndex: Integer; const AName: string;
      AMin, AMax, ADefault: Single; const ASuffix: string = '');
    { Raw phase index for a context; the caller wraps it with its PhaseCount. }
    function FramePhase(const Ctx: TDemoContext): Integer;
    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); virtual; abstract;
    { Measured values for status.log.  Override in every demo: the automation
      path fails when a demo cannot state what it computed. }
    procedure Report(const ALog: TStrings); virtual;
  end;

  { A raster preview bound to one page rectangle.

      The raster is converted to an FMX bitmap once and cached.  A scene bumps
      the generation counter after it rebuilds a raster, so a paint that only
      re-lays out the page does not reconvert 76800 pixels per slot. }
  TRasterSlot = class
  private
    FBitmap: TBitmap;
    FGeneration: Integer;
    FConverted: Integer;
    FConvertCount: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    { Marks the cached bitmap stale.  Call it right after rebuilding ARaster. }
    procedure Invalidate;
    { Draws ARaster letterboxed into R.  Returns the rectangle the picture
      actually occupies, so a caller can put a caption underneath. }
    function Draw(D: TDrawEngine; const R: TDERect; ARaster: TMRaster): TDERect;
    property Bitmap: TBitmap read FBitmap;
    property ConvertCount: Integer read FConvertCount;
  end;

{ ---------------------------- colour vocabulary --------------------------- }

function C(r, g, b, a: Single): TDEColor;
function BgColor: TDEColor;
function PanelColor: TDEColor;
function InkColor: TDEColor;
function MutedColor: TDEColor;
function AccentColor: TDEColor;
function GreenColor: TDEColor;
function AmberColor: TDEColor;
function PinkColor: TDEColor;
function VioletColor: TDEColor;

{ ------------------------------ page geometry ----------------------------- }

procedure Panel(D: TDrawEngine; const R: TDERect; Fill, Stroke: TDEColor;
  LineWidth: Single = 1.0);
procedure TextAt(D: TDrawEngine; X, Y, MaxWidth: Single; const S: string;
  Size: Single; Color: TDEColor);
procedure TextCenter(D: TDrawEngine; const R: TDERect; const S: string;
  Size: Single; Color: TDEColor);
procedure Eyebrow(D: TDrawEngine; X, Y: Single; const S: string;
  Color: TDEColor);
function ContentRect(const Ctx: TDemoContext): TDERect;
{ Vertical slice AIndex of ACount inside R, separated by a fixed gutter. }
function ColumnRect(const R: TDERect; AIndex, ACount: Integer;
  Gutter: Single = 20): TDERect;
{ Horizontal slice AIndex of ACount inside R. }
function RowRect(const R: TDERect; AIndex, ACount: Integer;
  Gutter: Single = 14): TDERect;
procedure StatCard(D: TDrawEngine; const R: TDERect;
  const LabelText, ValueText, NoteText: string; Accent: TDEColor);
{ Page chrome.  Both routines are driven by the context size, so the same
  page survives a window resize in the live path and keeps its layout at
  1600 x 900 in the capture path.

  AEyebrow is the product line above the code line.  It defaults to the string
  the motion series has always used, so existing callers are unaffected; a demo
  built on other libraries (the codec comparison page, for instance) passes its
  own so the page does not credit the wrong unit. }
procedure DrawHeader(D: TDrawEngine; const Ctx: TDemoContext;
  const Code, Title, Subtitle: string;
  const AEyebrow: string = 'Z.MEMORYRASTER  /  LIVE FMX CANVAS';
  const ARightLine: string = '');
procedure DrawFooter(D: TDrawEngine; const Ctx: TDemoContext; const Note: string;
  const ARightLine: string = '');
{ One page cell: accent bar, title, note line, a letterboxed raster preview in
  the middle and two caption lines at the bottom.  Every demo needs exactly
  this, so it lives here and not three times in three form units.

    ARaster nil     the preview is skipped and only the frame is drawn,
                    which keeps a cell looking right while a demo has no
                    picture for it yet. }
procedure PictureCell(D: TDrawEngine; const R: TDERect; ASlot: TRasterSlot;
  ARaster: TMRaster; const ATitle, ANote, AFoot1, AFoot2: string;
  Accent: TDEColor);

{ ------------------------------ raster helpers ---------------------------- }

{ Deterministic synthetic scene.

    APanX / APanY     background translation in pixels (ground truth motion)
    ADiscX / ADiscY   centre of the moving disc, radius 26
    ASquareX/ASquareY centre of the 32 x 32 moving square
    ANoise            amplitude of the hash noise floor, in levels (0..8)

  The texture is sampled in translated space, so the background layer of two
  consecutive phases differs by exactly (APanX, APanY). }
procedure BuildSceneFrame(Out_: TMRaster; APanX, APanY, ADiscX, ADiscY,
  ASquareX, ASquareY: Integer; ANoise: Integer = 3);

{ Scene parameters for phase N of the demo cycle.  Shared by all three demos
  so a capture of 277 and a capture of 278 describe the same footage. }
procedure SceneParams(const APhase: Integer; out PanX, PanY, DiscX, DiscY,
  SquareX, SquareY: Integer);

function BuildGray(Src: TMRaster): TMRaster;
{ Luma copy.  The target raster keeps its identity, so a scene can rebuild
  its planes in place instead of reallocating them per phase. }
procedure BuildGrayTo(Src, Dst: TMRaster);
{ |A - B| per pixel, luma domain, multiplied by Gain and clamped to 255. }
function BuildAbsDiff(A, B: TMRaster; Gain: Double): TMRaster;
{ Mean squared error over the three colour channels, 0 when the inputs differ
  in size (which is a caller error, not a number worth inventing). }
function RasterMSE(A, B: TMRaster): Double;
function RasterPSNR(A, B: TMRaster): Double;
function RasterMaxDiff(A, B: TMRaster): Integer;

implementation

{ ------------------------------- palette ---------------------------------- }

function C(r, g, b, a: Single): TDEColor;
begin
  Result := DEColor(r, g, b, a);
end;

function BgColor: TDEColor;
begin
  Result := C(0.0, 0.0, 0.0, 1.0);
end;

function PanelColor: TDEColor;
begin
  Result := C(0.060, 0.078, 0.105, 1.0);
end;

function InkColor: TDEColor;
begin
  Result := C(0.930, 0.950, 0.980, 1.0);
end;

function MutedColor: TDEColor;
begin
  Result := C(0.520, 0.575, 0.650, 1.0);
end;

function AccentColor: TDEColor;
begin
  Result := C(0.200, 0.800, 0.950, 1.0);
end;

function GreenColor: TDEColor;
begin
  Result := C(0.350, 0.930, 0.610, 1.0);
end;

function AmberColor: TDEColor;
begin
  Result := C(1.000, 0.720, 0.250, 1.0);
end;

function PinkColor: TDEColor;
begin
  Result := C(1.000, 0.360, 0.560, 1.0);
end;

function VioletColor: TDEColor;
begin
  Result := C(0.620, 0.450, 1.000, 1.0);
end;

{ ---------------------------- chrome helpers ------------------------------ }

procedure Panel(D: TDrawEngine; const R: TDERect; Fill, Stroke: TDEColor;
  LineWidth: Single);
begin
  D.FillBox(R, Fill);
  D.DrawBox(R, Stroke, LineWidth);
end;

procedure TextAt(D: TDrawEngine; X, Y, MaxWidth: Single; const S: string;
  Size: Single; Color: TDEColor);
begin
  D.DrawText(S, Size, RectV2(X, Y, X + MaxWidth, Y + Size * 1.8), Color, False);
end;

procedure TextCenter(D: TDrawEngine; const R: TDERect; const S: string;
  Size: Single; Color: TDEColor);
begin
  D.DrawText(S, Size, R, Color, True);
end;

procedure Eyebrow(D: TDrawEngine; X, Y: Single; const S: string;
  Color: TDEColor);
begin
  D.DrawText(S, 12, RectV2(X, Y, X + 1000, Y + 22), Color, False);
  D.DrawLine(Vec2(X, Y + 20), Vec2(X + 34, Y + 20), Color, 2);
end;

function ContentRect(const Ctx: TDemoContext): TDERect;
begin
  Result := RectV2(62, 218, Ctx.Width - 62, Ctx.Height - 74);
end;

function ColumnRect(const R: TDERect; AIndex, ACount: Integer;
  Gutter: Single): TDERect;
var
  Total, W, X0: Single;
begin
  Total := R[1, 0] - R[0, 0];
  W := (Total - Gutter * (ACount - 1)) / ACount;
  X0 := R[0, 0] + AIndex * (W + Gutter);
  Result := RectV2(X0, R[0, 1], X0 + W, R[1, 1]);
end;

function RowRect(const R: TDERect; AIndex, ACount: Integer;
  Gutter: Single): TDERect;
var
  Total, H, Y0: Single;
begin
  Total := R[1, 1] - R[0, 1];
  H := (Total - Gutter * (ACount - 1)) / ACount;
  Y0 := R[0, 1] + AIndex * (H + Gutter);
  Result := RectV2(R[0, 0], Y0, R[1, 0], Y0 + H);
end;

procedure StatCard(D: TDrawEngine; const R: TDERect;
  const LabelText, ValueText, NoteText: string; Accent: TDEColor);
begin
  Panel(D, R, C(0.075, 0.095, 0.125, 1.0), C(0.2, 0.3, 0.4, 0.55), 1);
  D.FillBox(RectV2(R[0, 0], R[0, 1], R[0, 0] + 4, R[1, 1]), Accent);
  D.DrawText(LabelText, 11, RectV2(R[0, 0] + 18, R[0, 1] + 12, R[1, 0] - 12,
    R[0, 1] + 32), MutedColor, False);
  D.DrawText(ValueText, 26, RectV2(R[0, 0] + 18, R[0, 1] + 34, R[1, 0] - 12,
    R[0, 1] + 74), InkColor, False);
  D.DrawText(NoteText, 10, RectV2(R[0, 0] + 18, R[1, 1] - 24, R[1, 0] - 12,
    R[1, 1] - 6), Accent, False);
end;

procedure DrawHeader(D: TDrawEngine; const Ctx: TDemoContext;
  const Code, Title, Subtitle: string;
  const AEyebrow: string; const ARightLine: string);
var
  W: Single;
  sceneText: string;
begin
  W := Ctx.Width;
  D.FillBox(RectV2(0, 0, W, Ctx.Height), BgColor);
  D.FillEllipse(RectV2(-260, -330, 720, 520), C(0.08, 0.32, 0.50, 0.12));
  D.FillEllipse(RectV2(W - 620, -360, W + 220, 390), C(0.42, 0.16, 0.58, 0.10));

  D.FillBox(RectV2(0, 0, W, 3), AccentColor);
  Eyebrow(D, 62, 34, AEyebrow, AccentColor);
  D.DrawText(Code, 12, RectV2(62, 58, 620, 80), MutedColor, False);
  D.DrawText(Title, 44, RectV2(62, 84, W - 230, 152), InkColor, False);
  D.DrawText(Subtitle, 16, RectV2(64, 156, W - 240, 192), MutedColor, False);

  { A page that is not a timeline (a lab, a comparison) passes its own line,
    because a phase counter there would count nothing. }
  if ARightLine <> '' then
      sceneText := ARightLine
  else
      sceneText := Format('PHASE %d  /  %d', [Ctx.SceneIndex, Ctx.SceneCount]);
  D.DrawText(sceneText, 12, RectV2(W - 330, 48, W - 62, 70), MutedColor, False);
  D.DrawText('LIVE FMX CANVAS', 12, RectV2(W - 330, 70, W - 62, 92), AccentColor,
    False);
  D.DrawLine(Vec2(62, 205), Vec2(W - 62, 205), C(0.3, 0.42, 0.52, 0.4), 1);
end;

procedure DrawFooter(D: TDrawEngine; const Ctx: TDemoContext; const Note: string;
  const ARightLine: string);
var
  W, H: Single;
  rightText: string;
begin
  W := Ctx.Width;
  H := Ctx.Height;
  D.DrawLine(Vec2(62, H - 58), Vec2(W - 62, H - 58), C(0.3, 0.42, 0.52, 0.3), 1);
  D.DrawText(Note, 11, RectV2(62, H - 44, W - 300, H - 20), MutedColor, False);
  if ARightLine <> '' then
      rightText := ARightLine
  else
      rightText := Format('LIVE FMX CANVAS  /  FRAME %03d', [Ctx.SceneIndex]);
  D.DrawText(rightText, 11, RectV2(W - 340, H - 44, W - 62, H - 20), MutedColor,
    False);
end;

{ ------------------------------- scene base ------------------------------- }

constructor TDemoScene.Create(const AMeta: TDemoMeta);
begin
  inherited Create;
  Meta := AMeta;
  LiveParamCount := 0;
  PhaseCount := 4;
  FillChar(LiveParams, SizeOf(LiveParams), 0);
end;

procedure TDemoScene.SetLiveParamSpec(AIndex: Integer; const AName: string;
  AMin, AMax, ADefault: Single; const ASuffix: string);
begin
  if (AIndex < 0) or (AIndex > 2) then
      Exit;
  LiveParams[AIndex].Name := AName;
  LiveParams[AIndex].Min := AMin;
  LiveParams[AIndex].Max := AMax;
  LiveParams[AIndex].Default := ADefault;
  LiveParams[AIndex].Suffix := ASuffix;
  if AIndex >= LiveParamCount then
      LiveParamCount := AIndex + 1;
end;

function TDemoScene.FramePhase(const Ctx: TDemoContext): Integer;
var
  Raw: Integer;
begin
  { Automation passes Time = 0.90 * (index + 1), so this maps frame N of a
    capture onto phase N+1 and the live clock onto the same cadence.  A
    negative or zero time (a paint before the timer ever fired) maps to 0. }
  Raw := Trunc(Ctx.Time / PHASE_PERIOD);
  if Raw < 0 then
      Raw := 0;
  if PhaseCount > 0 then
      Result := Raw mod PhaseCount
  else
      Result := 0;
end;

procedure TDemoScene.Report(const ALog: TStrings);
begin
  { Base scene reports nothing but its identity; concrete scenes add numbers. }
  ALog.Add('scene=' + Meta.FileBase);
end;

{ ------------------------------- raster slot ----------------------------- }

constructor TRasterSlot.Create;
begin
  inherited Create;
  FBitmap := TBitmap.Create;
  FGeneration := 0;
  FConverted := -1;
  FConvertCount := 0;
end;

destructor TRasterSlot.Destroy;
begin
  FBitmap.Free;
  inherited Destroy;
end;

procedure TRasterSlot.Invalidate;
begin
  Inc(FGeneration);
end;

function TRasterSlot.Draw(D: TDrawEngine; const R: TDERect;
  ARaster: TMRaster): TDERect;
var
  SW, SH, AW, AH, Scale, DW, DH, X0, Y0: Single;
begin
  if (ARaster = nil) or (ARaster.Width <= 0) or (ARaster.Height <= 0) then
    begin
      Panel(D, R, C(0.040, 0.055, 0.080, 1), C(0.14, 0.20, 0.28, 0.6), 1);
      TextCenter(D, R, 'NO DATA', 14, MutedColor);
      Exit(R);
    end;

  { One conversion per rebuild.  MemoryBitmapToBitmap walks every pixel, so
    calling it from a paint would throw away the work the analysis just did. }
  if FConverted <> FGeneration then
    begin
      FBitmap.SetSize(ARaster.Width, ARaster.Height);
      MemoryBitmapToBitmap(ARaster, FBitmap);
      FConverted := FGeneration;
      Inc(FConvertCount);
    end;

  SW := ARaster.Width;
  SH := ARaster.Height;
  AW := R[1, 0] - R[0, 0];
  AH := R[1, 1] - R[0, 1];
  Scale := Min(AW / SW, AH / SH);
  DW := SW * Scale;
  DH := SH * Scale;
  X0 := R[0, 0] + (AW - DW) * 0.5;
  Y0 := R[0, 1] + (AH - DH) * 0.5;

  Result := RectV2(X0, Y0, X0 + DW, Y0 + DH);
  D.DrawPicture(FBitmap, RectV2(0, 0, SW, SH), Result, 1.0);
  D.DrawBox(Result, C(0.28, 0.40, 0.54, 0.9), 1);
end;

{ ------------------------------ raster helpers ---------------------------- }

{ Integer hash noise: deterministic across runs and platforms, unlike anything
  that depends on a random generator state. }
function HashNoise(X, Y, Seed: Integer): Integer; inline;
begin
  Result := ((X * 73856093) xor (Y * 19349663) xor (Seed * 83492791)) and $FF;
end;

procedure SceneParams(const APhase: Integer; out PanX, PanY, DiscX, DiscY,
  SquareX, SquareY: Integer);
begin
  { Background pans 3 px per phase on both axes, the disc travels 7 px, the
    square 5 px.  Three distinct velocities is the smallest arrangement where
    a block grid has to choose between layers. }
  PanX := APhase * 3;
  PanY := APhase * 2;
  DiscX := 70 + APhase * 7;
  DiscY := 96 + APhase * 4;
  SquareX := 210 - APhase * 5;
  SquareY := 170 + APhase * 3;
end;

procedure BuildSceneFrame(Out_: TMRaster; APanX, APanY, ADiscX, ADiscY,
  ASquareX, ASquareY: Integer; ANoise: Integer);
const
  DISC_R = 26;
  DISC_R2 = DISC_R * DISC_R;
  SQ_HALF = 16;
var
  x, y, sx, sy, tx, ty, du, v, n, d2: Integer;
  shade, dr, dg, db: Integer;
  InDisc, InSquare: Boolean;

  { Positive remainder.  Pascal's mod keeps the sign of the dividend, so a
    texture sampled at negative sx would otherwise produce negative indices. }
  function PosMod(const AValue, APeriod: Integer): Integer; inline;
  begin
    Result := ((AValue mod APeriod) + APeriod) mod APeriod;
  end;

begin
  if (Out_.Width <> FRAME_W) or (Out_.Height <> FRAME_H) then
      Out_.SetSize(FRAME_W, FRAME_H);
  Out_.ReadyBits;

  for y := 0 to FRAME_H - 1 do
    for x := 0 to FRAME_W - 1 do
      begin
        { Texture space.  Subtracting the pan makes the background a pure
          translation of the same pattern, which is the ground truth every
          estimator in the series is measured against. }
        sx := x - APanX;
        sy := y - APanY;

        { A smooth low frequency field, deliberately free of high frequency
          detail.  The first version of this scene used an 8 pixel checker,
          which made a 3 pixel pan change the pattern at *every* pixel: the
          residual then covered the whole frame and no threshold could
          separate motion from texture.  The gradient here is about one level
          per pixel, so a 3 pixel pan costs about 4 levels while a moving
          object edge costs over 100. }
        v := 88
          + Round(14 * Sin(sx * 0.0785))     { period 80 px, ~1.1 level/px }
          + Round(12 * Sin(sy * 0.1047))     { period 60 px, ~1.25 level/px }
          + Round(8 * Sin((sx + sy * 2) * 0.0455));

        { Sparse thin structure: three high contrast lines in texture space.
          They are the only part of the background that survives a pan as a
          residual band, and the opening kernel is what removes those bands. }
        tx := PosMod(sx, 80);
        if tx <= 1 then
            v := v + 62;
        ty := PosMod(sy, 80);
        if ty <= 1 then
            v := v + 44;
        du := PosMod(sx + sy, 120);
        if du <= 1 then
            v := v + 50;

        { Foreground layers are placed in absolute coordinates: they must
          move at their own speed, not with the panned texture. }
        d2 := Sqr(x - ADiscX) + Sqr(y - ADiscY);
        InDisc := d2 < DISC_R2;
        InSquare := (Abs(x - ASquareX) <= SQ_HALF) and
          (Abs(y - ASquareY) <= SQ_HALF);

        if InDisc then
          begin
            shade := 232 - (90 * d2) div DISC_R2;
            dr := shade;
            dg := (shade * 72) div 100;
            db := (shade * 42) div 100;
          end
        else if InSquare then
          begin
            dr := 120;
            dg := 232;
            db := 236;
          end
        else
          begin
            dr := (v * 78) div 100;
            dg := (v * 88) div 100;
            db := v;
          end;

        if ANoise > 0 then
          begin
            { Normalised by 128, not by an arbitrary constant: the amplitude
              argument is in levels, so ANoise = 3 really means +-3 levels.
              Dividing by 42 (the first attempt) produced +-9 levels, which
              pushed every pixel of a 3 level threshold above the limit and
              turned the change mask into a full frame blob. }
            n := HashNoise(sx, sy, 7) - 128;
            n := (n * ANoise) div 128;
            Inc(dr, n);
            Inc(dg, n);
            Inc(db, n);
          end;

        Out_[x, y] := RColor(Byte(Min(Max(dr, 0), 255)), Byte(Min(Max(dg, 0), 255)),
          Byte(Min(Max(db, 0), 255)), 255);
      end;
end;

function BuildGray(Src: TMRaster): TMRaster;
begin
  Result := TMRaster.Create;
  if Src = nil then
      Exit;
  BuildGrayTo(Src, Result);
end;

procedure BuildGrayTo(Src, Dst: TMRaster);
var
  x, y, g: Integer;
begin
  if (Src = nil) or (Dst = nil) then
      Exit;
  Dst.SetSize(Src.Width, Src.Height);
  Dst.ReadyBits;
  for y := 0 to Src.Height - 1 do
    for x := 0 to Src.Width - 1 do
      begin
        { RColor2Gray is the library luma, so this plane agrees with the
          plane the motion estimator builds internally. }
        g := RColor2Gray(Src[x, y]);
        Dst[x, y] := RColor(g, g, g, 255);
      end;
end;

function BuildAbsDiff(A, B: TMRaster; Gain: Double): TMRaster;
var
  x, y, d, g: Integer;
  ca, cb: TRColor;
begin
  Result := TMRaster.Create;
  if (A = nil) or (B = nil) then
      Exit;
  if (A.Width <> B.Width) or (A.Height <> B.Height) then
      Exit;
  Result.SetSize(A.Width, A.Height);
  Result.ReadyBits;
  for y := 0 to A.Height - 1 do
    for x := 0 to A.Width - 1 do
      begin
        ca := A[x, y];
        cb := B[x, y];
        { Max channel distance, not the mean: a residual map that averages
          channels hides exactly the single-channel errors we want to see. }
        g := RColorDistanceMax(ca, cb);
        d := Round(g * Gain);
        if d > 255 then
            d := 255;
        Result[x, y] := RColor(d, d, d, 255);
      end;
end;

{ Per channel squared error of one pixel pair.  TRColorEntry is the library's
  own spelling for the packed colour record, so this agrees with every other
  consumer of TRColor instead of guessing a byte order. }
function ColorSSE(const C1, C2: TRColor): Integer; inline;
var
  e1, e2: TRColorEntry;
begin
  e1 := TRColorEntry(C1);
  e2 := TRColorEntry(C2);
  Result := Sqr(e1.R - e2.R) + Sqr(e1.G - e2.G) + Sqr(e1.B - e2.B);
end;

function RasterMSE(A, B: TMRaster): Double;
var
  x, y: Integer;
  s: Double;
begin
  Result := 0;
  if (A = nil) or (B = nil) then
      Exit;
  if (A.Width <> B.Width) or (A.Height <> B.Height) or (A.Width <= 0) then
      Exit;
  s := 0;
  for y := 0 to A.Height - 1 do
    for x := 0 to A.Width - 1 do
        s := s + ColorSSE(A[x, y], B[x, y]);
  Result := s / (A.Width * A.Height * 3);
end;

function RasterPSNR(A, B: TMRaster): Double;
var
  m: Double;
begin
  m := RasterMSE(A, B);
  if m <= 0 then
      Exit(99.0);
  Result := 10 * Log10(255.0 * 255.0 / m);
end;

function RasterMaxDiff(A, B: TMRaster): Integer;
var
  x, y, d, m: Integer;
begin
  Result := 0;
  if (A = nil) or (B = nil) then
      Exit;
  if (A.Width <> B.Width) or (A.Height <> B.Height) then
      Exit;
  m := 0;
  for y := 0 to A.Height - 1 do
    for x := 0 to A.Width - 1 do
      begin
        d := RColorDistanceMax(A[x, y], B[x, y]);
        if d > m then
            m := d;
      end;
  Result := m;
end;

{ ------------------------------ page cell --------------------------------- }

procedure PictureCell(D: TDrawEngine; const R: TDERect; ASlot: TRasterSlot;
  ARaster: TMRaster; const ATitle, ANote, AFoot1, AFoot2: string;
  Accent: TDEColor);
var
  Arena: TDERect;
begin
  Panel(D, R, PanelColor, C(0.18, 0.26, 0.36, 0.7), 1);
  { The accent bar is what makes a page of six identical frames readable at a
    glance: each column keeps one colour for its whole vertical run. }
  D.FillBox(RectV2(R[0, 0], R[0, 1], R[0, 0] + 3, R[0, 1] + 24), Accent);
  TextAt(D, R[0, 0] + 12, R[0, 1] + 5, 420, ATitle, 14, InkColor);
  TextAt(D, R[0, 0] + 12, R[0, 1] + 25, 430, ANote, 10, MutedColor);
  Arena := RectV2(R[0, 0] + 12, R[0, 1] + 46, R[1, 0] - 12, R[1, 1] - 44);
  if (ASlot <> nil) and (ARaster <> nil) then
      ASlot.Draw(D, Arena, ARaster);
  TextAt(D, R[0, 0] + 12, R[1, 1] - 40, 440, AFoot1, 10, MutedColor);
  TextAt(D, R[0, 0] + 12, R[1, 1] - 24, 440, AFoot2, 10, Accent);
end;

end.
