unit _FFMPEG_Kit;

{
  SHARED PAGE KIT FOR THE FFMPEG DEMO PORT
  ========================================

  Provenance
  ----------
  Delphi originals: S:\FFMPEG_Demo\_900_..\_900_MotionDemo.Chrome.pas (the page
  vocabulary) and the per-demo FMX/VCL form units (the live verbs).  Both
  originals carry one copy of the same scaffolding per demo; this port keeps a
  single copy in ..\Common so the five pages cannot drift apart.

  WHAT LIVES HERE
  ---------------
    * the 1600 x 900 authoring surface and the colour vocabulary,
    * TDemoScene: the page contract - Render for one frame, Report for the run
      log, and the live verbs (mouse, wheel, key, tick) the host forwards,
    * the page geometry helpers (Panel, TextAt, TextAt rows/columns, StatCard,
      DrawHeader, DrawFooter, PictureCell, TRasterSlot).

  WHAT DOES NOT LIVE HERE
  -----------------------
  No LCL, no FMX, no VCL.  A page unit compiles and renders in a plain FPC
  program, which is how every page was tested before a window existed.

  WHAT CHANGED AGAINST THE DELPHI SOURCE
  --------------------------------------
    * names: the originals mix C_ and Pascal_Case spellings per demo
      (Mouse_Move here, MouseDown there).  One spelling is used throughout.
    * TRasterSlot no longer converts a TMRaster into an FMX TBitmap: the draw
      engine takes the raster directly, so the conversion - and its cache - is
      gone.  The class stays because the page code asks it to hold the "one
      preview per lane" contract.
    * the backend caption says OPENGL instead of FMX: the port really presents
      through Z.DrawEngine.LCL.OpenGL, and a page that names the wrong backend
      is a lie in the product.
    * TStopwatch (Delphi RTL) does not exist in FPC 3.2.2; the pages use
      Now_MS below, which is what the measurement engine already used.
}

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.PascalStrings, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine;

const
  { Authoring resolution.  Automated captures are always produced at this size,
    so a PNG from the automation path is pixel comparable with a PNG from the
    interactive path. }
  DEMO_WIDTH = 1600;
  DEMO_HEIGHT = 900;

  { Phase cadence of the live animation, in seconds.  The automation path uses
    the same value so frame N of a capture and the live frame at 0.90 * N show
    the same data. }
  PHASE_PERIOD = 0.90;

  { Raster text size correction; see TPortRasterText for the measurement. }
  PORT_TEXT_SCALE = 0.72;

  { Virtual key codes the pages compare against.  Spelled out here because a
    page unit must not depend on FMX.Types or on the LCL for a number that both
    toolkits agree on.  The values are the Windows virtual key codes. }
  vkEscape = 27;
  vkReturn = 13;
  vkSpace = 32;
  vkPrior = 33;
  vkNext = 34;
  vkEnd = 35;
  vkHome = 36;
  vkLeft = 37;
  vkUp = 38;
  vkRight = 39;
  vkDown = 40;
  vkMinus = 189;
  { The function keys.  They were missing, so every page wrote its own
    "vkF1 = 112" by hand and the host had no name at all for F4 - which is why
    Alt+F4 went unhandled until a live session showed the window would not
    close. }
  vkF1 = 112;
  vkF2 = 113;
  vkF3 = 114;
  vkF4 = 115;

type
  { A raster output whose text is drawn at PORT_TEXT_SCALE of the requested
    size.

    Why this exists, measured rather than assumed: the Delphi pages were drawn
    through Z.DrawEngine.FMX, whose canvas maps the size argument to a point
    size, while the raster backend maps it to a pixel size in a wider face.  The
    900 title "CODEC COMPARE LAB" at size 44 measured 433 x 32 px in the Delphi
    capture and 616 x 44 px here - 1.42x wider, which pushed the subtitle into
    the title, the toolbar help into the buttons and the footer note under the
    footer caption.  Scaling every text size once, at the output interface, is
    the only place the whole page can be brought back to its authored
    proportions without editing a single layout number in the page.

    0.72 is the measured ratio (433/616 = 0.703 by width, 32/44 = 0.727 by
    height); it is a constant of the backend, not a looks-better guess. }
  TPortRasterText = class(TDrawEngine_Raster)
  public
    procedure DrawText(Shadow: Boolean; Text: SystemString; Size: TDEFloat;
      r: TDERect; COLOR: TDEColor; center: Boolean; RotateVec: TDEVec;
      Angle: TDEFloat); override;
    function GetTextSize(const Text: SystemString; Size: TDEFloat): TDEVec; override;
  end;

  { One page descriptor, kept verbatim from the Delphi suite so the port stays
    comparable with its original. }
  TDemoMeta = record
    FileBase: string;
    Title: string;
    Subtitle: string;
    Description: string;
  end;

  { A live parameter exposed by a page.  The FFMPEG labs drive their one knob
    (the quantiser) through their own toolbar, so this record only exists for
    the pages that still want the host's parameter deck. }
  TDemoLiveParam = record
    Name: string;
    Min: Single;
    Max: Single;
    Default: Single;
    Suffix: string;
  end;

  { Everything a page needs for one frame.  There is no output target in here:
    a demo writes its files through its own work path, never through the scene
    renderer. }
  TDemoContext = record
    Width: Integer;
    Height: Integer;
    Time: Double;
    SceneIndex: Integer;
    SceneCount: Integer;
    LiveParam: array [0 .. 2] of Single;
    LiveActive: Boolean;
  end;

  { Base class for a portable page.

    Render draws one frame into the engine it is given; the engine may be the
    one bound to the OpenGL surface (live) or one bound to an off screen raster
    (automation).  A page must never assume which. }
  TDemoScene = class
  public
    Meta: TDemoMeta;
    LiveParamCount: Integer;
    LiveParams: array [0 .. 2] of TDemoLiveParam;
    { Number of distinct phases the live clock cycles through.  0 means the
      page is a fixed experiment and the clock changes nothing. }
    PhaseCount: Integer;
    { True while the host is running an unattended session.  The pages use it to
      start their measurement inside the first render, because a capture has
      nobody to press RUN. }
    AutoMode: Boolean;
    { True when --ui-log was given: pointer and key events are written to
      <exe>_ui.log so a scripted session can be read back. }
    UiLogEnabled: Boolean;

    constructor Create(const AMeta: TDemoMeta);
    procedure SetLiveParamSpec(AIndex: Integer; const AName: string;
      AMin, AMax, ADefault: Single; const ASuffix: string = '');
    { Raw phase index for a context; PhaseCount wraps it. }
    function FramePhase(const Ctx: TDemoContext): Integer;

    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); virtual; abstract;
    { Measured values for the run log.  Override in every page: the automation
      path fails when a page cannot state what it computed. }
    procedure Report(const ALog: TStrings); virtual;

    { ---------------------------- live verbs ------------------------------
      Every one returns True when what it did changes the picture, which is the
      host's signal to repaint.  Default implementations do nothing: a page
      that is a fixed report has no verbs to offer. }
    procedure Tick; virtual;
    function MouseMove(const X, Y: Single): Boolean; virtual;
    function MouseDown(const X, Y: Single): Boolean; virtual;
    function MouseUp(const X, Y: Single): Boolean; virtual;
    function MouseWheel(const ADelta: Integer): Boolean; virtual;
    { Same, plus where the pointer was: charts zoom and logs scroll under the
      cursor.  Defaults to MouseWheel so a page implements only what it needs. }
    function MouseWheelAt(const X, Y: Single;
      const ADelta: Integer): Boolean; virtual;
    function KeyDown(var AKey: Word): Boolean; virtual;
    { One line of page state, written next to every UI event. }
    function Snapshot: string; virtual;
    { True once, when the page asked for a PNG of itself (the 'S' key). }
    function TakeSaveRequest: Boolean; virtual;
    procedure SetAutoMode(const AValue: Boolean); virtual;
    { The surface size, told when it changes rather than when it is painted.

      A page that lays itself out from the surface needs to know the size before
      the next paint, because a click can arrive first: measured in a live
      session, a click 1.3 s after a resize was hit tested against the previous
      size's rectangles and landed on the wrong tile.  Default does nothing -
      pages that render into a fixed raster have no use for it. }
    procedure SetSurface(const AW, AH: Integer); virtual;
    { Appends one pointer/key event to <exe>_ui.log when that was asked for. }
    procedure LogUi(const AText: string); virtual;
  end;

  { A raster preview bound to one page rectangle.

    The Delphi original converted the raster into an FMX bitmap once per
    rebuild, because its presenter took a TBitmap.  TDrawEngine.DrawPicture
    takes a TMRaster, so the port draws the raster itself and the conversion
    counter disappears.  Invalidate is kept: pages bump it after rebuilding a
    preview and the class uses it to decide nothing - it exists so a page does
    not have to know how the picture reaches the screen. }
  TRasterSlot = class
  private
    FGeneration: Integer;
  public
    constructor Create;
    { Marks the cached picture stale.  Call it right after rebuilding ARaster. }
    procedure Invalidate;
    { Draws ARaster letterboxed into R.  Returns the rectangle the picture
      actually occupies, so a caller can put a caption underneath. }
    function Draw(D: TDrawEngine; const R: TDERect; ARaster: TMRaster): TDERect;
    property Generation: Integer read FGeneration;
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

{ Largest size no greater than AStart at which S fits AMaxWidth, but never
  below AMin.  The raster face carries a fixed advance padding per glyph, so a
  long line at a small size measures wider than the same line did through the
  FMX canvas; a footer caption would then run underneath the caption on the
  right.  Measuring with the same interface that will draw the text is the only
  honest way to fit it. }
function Fit_Text_Size(D: TDrawEngine; const S: string; AMaxWidth, AStart,
  AMin: Single): Single;
{ Two page lines that must not run into each other: draws S left aligned in
  ARow, shrinking it until it stops before ARight. }
procedure TextFit(D: TDrawEngine; const ARow: TDERect; const S: string;
  ARight: Single; AStart, AMin: Single; Color: TDEColor);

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
{ Page chrome.  Both routines are driven by the context size, so the same page
  survives a window resize in the live path and keeps its layout at 1600 x 900
  in the capture path. }
procedure DrawHeader(D: TDrawEngine; const Ctx: TDemoContext;
  const Code, Title, Subtitle: string;
  const AEyebrow: string = 'Z.FFMPEG  /  LIVE OPENGL CANVAS';
  const ARightLine: string = '');
procedure DrawFooter(D: TDrawEngine; const Ctx: TDemoContext; const Note: string;
  const ARightLine: string = '');
{ One page cell: accent bar, title, note line, a letterboxed raster preview in
  the middle and two caption lines at the bottom.  Every lane of every codec
  page needs exactly this. }
procedure PictureCell(D: TDrawEngine; const R: TDERect; ASlot: TRasterSlot;
  ARaster: TMRaster; const ATitle, ANote, AFoot1, AFoot2: string;
  Accent: TDEColor);

{ ------------------------------ small helpers ---------------------------- }

{ Milliseconds from the wall clock.  Only differences are used. }
function Now_MS: Int64;
{ Files next to the exe carry the exe base name, so several demos may share one
  binary folder without overwriting each other. }
function ExeFolder: string;
function ExeBase: string;
function ArtifactPath(const ASuffix: string): string;
{ Flushes ARaster as an image file and reports whether the file is non trivial. }
function SaveRasterPNG(ARaster: TMRaster; const FileName: string): Boolean;
function FileBytes(const FileName: string): Int64;

implementation

{ ---------------------------- text scaling -------------------------------- }

procedure TPortRasterText.DrawText(Shadow: Boolean; Text: SystemString;
  Size: TDEFloat; r: TDERect; COLOR: TDEColor; center: Boolean; RotateVec: TDEVec;
  Angle: TDEFloat);
begin
  inherited DrawText(Shadow, Text, Size * PORT_TEXT_SCALE, r, COLOR, center,
    RotateVec, Angle);
end;

function TPortRasterText.GetTextSize(const Text: SystemString;
  Size: TDEFloat): TDEVec;
begin
  { The measurement has to shrink with the drawing, otherwise every centred
    label is laid out for a width the renderer will not produce. }
  Result := inherited GetTextSize(Text, Size * PORT_TEXT_SCALE);
end;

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

function Fit_Text_Size(D: TDrawEngine; const S: string; AMaxWidth, AStart,
  AMin: Single): Single;
var
  W: Single;
begin
  Result := AStart;
  if (D = nil) or (D.DrawInterface = nil) or (S = '') then
      Exit;
  while Result > AMin do
    begin
      W := D.DrawInterface.GetTextSize(S, Result)[0];
      if W <= AMaxWidth then
          Exit;
      Result := Result - 0.5;
    end;
end;

procedure TextFit(D: TDrawEngine; const ARow: TDERect; const S: string;
  ARight: Single; AStart, AMin: Single; Color: TDEColor);
var
  Size: Single;
begin
  Size := Fit_Text_Size(D, S, ARight - ARow[0, 0], AStart, AMin);
  D.DrawText(S, Size, RectV2(ARow[0, 0], ARow[0, 1], ARight, ARow[1, 1]),
    Color, False);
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
    because a phase counter there would count nothing.  The box is wide enough
    for a full caption: the 900 header line is 42 characters. }
  if ARightLine <> '' then
      sceneText := ARightLine
  else
      sceneText := Format('PHASE %d  /  %d', [Ctx.SceneIndex, Ctx.SceneCount]);
  D.DrawText(sceneText, 12, RectV2(W - 660, 48, W - 62, 70), MutedColor, False);
  D.DrawText('LIVE OPENGL CANVAS', 12, RectV2(W - 330, 70, W - 62, 92),
    AccentColor, False);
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
  { The right caption is fixed, so the note has to be fitted to what is left of
    it.  Shrinking to 9 pt keeps every word the author wrote; truncating would
    quietly drop the end of a sentence that says what the numbers are. }
  TextFit(D, RectV2(62, H - 44, W - 300, H - 20), Note, W - 372, 11, 9,
    MutedColor);
  if ARightLine <> '' then
      rightText := ARightLine
  else
      rightText := Format('LIVE OPENGL CANVAS  /  FRAME %03d', [Ctx.SceneIndex]);
  D.DrawText(rightText, 11, RectV2(W - 360, H - 44, W - 62, H - 20), MutedColor,
    False);
end;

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

{ ------------------------------- scene base ------------------------------- }

constructor TDemoScene.Create(const AMeta: TDemoMeta);
begin
  inherited Create;
  Meta := AMeta;
  LiveParamCount := 0;
  PhaseCount := 4;
  AutoMode := False;
  UiLogEnabled := False;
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
  { Base page reports nothing but its identity; a concrete page adds numbers. }
  ALog.Add('scene=' + Meta.FileBase);
end;

procedure TDemoScene.Tick;
begin
end;

function TDemoScene.MouseMove(const X, Y: Single): Boolean;
begin
  Result := False;
end;

function TDemoScene.MouseDown(const X, Y: Single): Boolean;
begin
  Result := False;
end;

function TDemoScene.MouseUp(const X, Y: Single): Boolean;
begin
  Result := False;
end;

function TDemoScene.MouseWheel(const ADelta: Integer): Boolean;
begin
  Result := False;
end;

{ Wheel with a position.  A page that zooms a chart or scrolls a log needs to
  know where the pointer is, and a page that only has one knob does not, so the
  position-carrying verb defaults to the plain one and no page has to implement
  both. }
function TDemoScene.MouseWheelAt(const X, Y: Single;
  const ADelta: Integer): Boolean;
begin
  Result := MouseWheel(ADelta);
end;

function TDemoScene.KeyDown(var AKey: Word): Boolean;
begin
  Result := False;
end;

function TDemoScene.Snapshot: string;
begin
  Result := 'page=idle';
end;

function TDemoScene.TakeSaveRequest: Boolean;
begin
  Result := False;
end;

procedure TDemoScene.SetAutoMode(const AValue: Boolean);
begin
  AutoMode := AValue;
end;

procedure TDemoScene.SetSurface(const AW, AH: Integer);
begin
end;

procedure TDemoScene.LogUi(const AText: string);
begin
  { The concrete page owns the file and the format; the base class only exists
    so the host can forward an event without knowing which page it drives. }
end;

{ ------------------------------- raster slot ----------------------------- }

constructor TRasterSlot.Create;
begin
  inherited Create;
  FGeneration := 0;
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
  D.DrawPicture(ARaster, RectV2(0, 0, SW, SH), Result, 1.0);
  D.DrawBox(Result, C(0.28, 0.40, 0.54, 0.9), 1);
end;

{ ------------------------------ small helpers ---------------------------- }

function Now_MS: Int64;
begin
  { Now has millisecond resolution on both compilers, and only differences are
    used, so no epoch normalisation is needed. }
  Result := Trunc(Now * 86400000);
end;

function ExeFolder: string;
begin
  Result := ExtractFilePath(ParamStr(0));
  if Result = '' then
      Result := IncludeTrailingPathDelimiter(GetCurrentDir);
end;

function ExeBase: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  if Result = '' then
      Result := 'demo';
end;

function ArtifactPath(const ASuffix: string): string;
begin
  Result := ExeFolder + ExeBase + ASuffix;
end;

function SaveRasterPNG(ARaster: TMRaster; const FileName: string): Boolean;
begin
  Result := False;
  if ARaster = nil then
      Exit;
  { TMRaster picks the encoder from the extension (.png/.bmp/.jpg). }
  ARaster.SaveToFile(FileName);
  Result := FileExists(FileName) and (FileBytes(FileName) > 0);
end;

function FileBytes(const FileName: string): Int64;
var
  SR: TSearchRec;
begin
  Result := 0;
  if FindFirst(FileName, faAnyFile, SR) = 0 then
    try
      Result := SR.Size;
    finally
      FindClose(SR);
    end;
end;

end.
