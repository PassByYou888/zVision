unit _901_LabUi.Kit;

{ Port note: the Delphi original had no dialect directive and used anonymous
  methods for the widget callbacks.  FPC 3.2.2, which this port is built with,
  has no anonymous methods at all, so every callback here is a plain "of
  object" method type.  That is the only structural change: the widgets, the
  geometry and the palette are the original ones. }
{$MODE DELPHI}{$H+}

{
  SHARED INTERACTION LAYER FOR THE LAB DEMOS
  ==========================================

  WHY THIS EXISTS
  ---------------
  The labs draw their pages through Z.DrawEngine and differ only in the
  framework that owns the window.  Drawing was already shared by accident;
  interaction was not shared at all, so both pages were pictures with no way
  in.  Everything a hand needs - buttons, sliders, tabs, hit testing, hover
  state, drag capture - lives here, framework free: it takes plain client pixel
  coordinates and paints through TDrawEngine.  A scene is then the same code on
  either side, which is the whole point.

  WHAT A WIDGET GUARANTEES
  ------------------------
  * Every widget stays inside its rect when it is drawn, whatever the label
    length: text is measured with GetTextSize and shortened with an ellipsis
    before it is painted.  On this engine text neither wraps nor clips, so an
    over-long label used to run off the canvas; that cannot happen through
    UiText.
  * A drag that starts on a slider keeps reporting to that slider even when the
    pointer leaves its rect, and stops on the button release - MouseDown
    returns True to mean "this widget captured the pointer".
  * MouseMove/MouseDown/MouseUp return True when they changed something worth
    repainting, so a host can repaint only when it matters.

  WHAT IT IS NOT
  --------------
  No focus ring, no tab order, no text entry, no keyboard handling: scenes own
  their own keys and call the widgets they want.  A lab page is not a form.

  COORDINATES
  -----------
  Client pixels, top-left origin, the same space the engine is sized to
  (SetSize(W, H)).  TDERect is TRectV2 = array[0..1] of TVec2 indexed [x, y],
  which is easy to misread, so scenes go through UiRect / UiL / UiT / UiR / UiB
  instead of indexing it directly.
}

interface

uses
  SysUtils, Classes, Math, Types,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine;

type
  TuiAlign = (uaLeft, uaCenter, uaRight);

  TuiButtonKind = (bkGhost, bkPrimary, bkWarn, bkToggle);

  { Widget callbacks.  A plain method type, so a scene can hand over one of its
    own methods and nothing anonymous has to cross a unit boundary. }
  TuiNotify = procedure of object;

  { One palette for both labs.  Values are 0..1 because TDEColor channels are
    singles; the page code used the same convention. }
  TuiTheme = record
    Bg: TDEColor;
    Panel: TDEColor;
    PanelAlt: TDEColor;
    PanelHot: TDEColor;
    Line: TDEColor;
    Ink: TDEColor;
    InkDim: TDEColor;
    InkFaint: TDEColor;
    Accent: TDEColor;
    AccentSoft: TDEColor;
    Good: TDEColor;
    Bad: TDEColor;
    Warn: TDEColor;
    class function Dark: TuiTheme; static;
  end;

  TuiButton = class
  private
    FRect: TDERect;
    FLabel: string;
    FKind: TuiButtonKind;
    FHot: Boolean;
    FDown: Boolean;
    FCaptured: Boolean;
    FEnabled: Boolean;
    FToggled: Boolean;
    FOnClick: TuiNotify;
  public
    constructor Create(const ARect: TDERect; const ALabel: string;
      AKind: TuiButtonKind = bkGhost);
    procedure Draw(const D: TDrawEngine; const T: TuiTheme);
    function MouseMove(X, Y: Single): Boolean;
    function MouseDown(X, Y: Single): Boolean;
    function MouseUp(X, Y: Single): Boolean;
    function Contains(X, Y: Single): Boolean;
    property Rect: TDERect read FRect write FRect;
    property Label_: string read FLabel write FLabel;
    property Kind: TuiButtonKind read FKind write FKind;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Toggled: Boolean read FToggled write FToggled;
    property Hot: Boolean read FHot;
    property OnClick: TuiNotify read FOnClick write FOnClick;
  end;

  { An integer or fractional slider with an optional snap step.  The knob is a
    filled circle; the filled part of the track is the accent colour, so the
    current value is readable at a glance. }
  TuiSlider = class
  private
    FRect: TDERect;
    FLabel: string;
    FMin, FMax, FStep: Single;
    FValue: Single;
    FIsInt: Boolean;
    FDragging: Boolean;
    FHot: Boolean;
    FEnabled: Boolean;
    FOnChange: TuiNotify;
    function Value_At(X: Single): Single;
    procedure Set_Value(const AValue: Single);
  public
    constructor Create(const ARect: TDERect; const ALabel: string;
      AMin, AMax: Single; AStep: Single = 0; AIsInt: Boolean = True);
    procedure Draw(const D: TDrawEngine; const T: TuiTheme);
    function MouseMove(X, Y: Single): Boolean;
    function MouseDown(X, Y: Single): Boolean;
    function MouseUp(X, Y: Single): Boolean;
    function Contains(X, Y: Single): Boolean;
    { Keyboard / external stepping, used by the arrow keys. }
    procedure Nudge(const ADirection: Integer);
    property Rect: TDERect read FRect write FRect;
    property Label_: string read FLabel;
    property Value: Single read FValue write Set_Value;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Dragging: Boolean read FDragging;
    property OnChange: TuiNotify read FOnChange write FOnChange;
  end;

  { A horizontal strip of tabs.  One index is always selected; clicking the
    selected tab again does nothing, so a scene can treat OnChange as "the page
    really changed". }
  TuiTabs = class
  private
    FRect: TDERect;
    FLabels: TStringList;
    FIndex: Integer;
    FHot: Integer;
    FOnChange: TuiNotify;
    function Tab_Rect(const AIndex: Integer): TDERect;
  public
    constructor Create(const ARect: TDERect; const ALabels: array of string);
    destructor Destroy; override;
    procedure Draw(const D: TDrawEngine; const T: TuiTheme);
    function MouseMove(X, Y: Single): Boolean;
    function MouseDown(X, Y: Single): Boolean;
    function MouseUp(X, Y: Single): Boolean;
    function Contains(X, Y: Single): Boolean;
    property Rect: TDERect read FRect write FRect;
    property Index: Integer read FIndex write FIndex;
    property OnChange: TuiNotify read FOnChange write FOnChange;
  end;

{ ---------------------------------------------------------------------------
  Rect helpers.  TDERect is indexed [x, y]; these read better at call sites.
  --------------------------------------------------------------------------- }
function UiRect(const L, T, R, B: Single): TDERect;
function UiL(const R: TDERect): Single;
function UiT(const R: TDERect): Single;
function UiR(const R: TDERect): Single;
function UiB(const R: TDERect): Single;
function UiW(const R: TDERect): Single;
function UiH(const R: TDERect): Single;
function UiMid(const R: TDERect): TVec2;
function UiInset(const R: TDERect; const ADx, ADy: Single): TDERect;
function UiOffset(const R: TDERect; const ADx, ADy: Single): TDERect;
function UiHit(const R: TDERect; const X, Y: Single): Boolean;

{ ---------------------------------------------------------------------------
  Text that cannot overflow.  UiFit shortens with a trailing "..." until the
  measured width fits; UiText always draws through UiFit.  Returns the width
  actually used so a caller can chain a second string after it.
  --------------------------------------------------------------------------- }
function UiFit(const D: TDrawEngine; const S: string; const ASize: TDEFloat;
  const AMaxW: TDEFloat): string;
function UiText(const D: TDrawEngine; const S: string; const ASize: TDEFloat;
  const R: TDERect; const C: TDEColor; const AAlign: TuiAlign = uaLeft): Single;

{ Signed number, never Format('%+').  Delphi's Format silently truncates when
  the + flag is present, which is how a number once vanished from a page. }
function UiDigits(const AIsInt: Boolean): string;

function UiSigned(const V: Double; const ADigits: string = '0.00'): string;
function UiKb(const ABytes: Int64): string;

procedure UiRule(const D: TDrawEngine; const X1, Y, X2: Single; const C: TDEColor);
procedure UiPanel(const D: TDrawEngine; const R: TDERect; const T: TuiTheme;
  const ATitle: string = '');

implementation

{ ------------------------------- geometry --------------------------------- }

function UiRect(const L, T, R, B: Single): TDERect;
begin
  Result := RectV2(L, T, R, B);
end;

function UiL(const R: TDERect): Single;
begin
  Result := R[0, 0];
end;

function UiT(const R: TDERect): Single;
begin
  Result := R[0, 1];
end;

function UiR(const R: TDERect): Single;
begin
  Result := R[1, 0];
end;

function UiB(const R: TDERect): Single;
begin
  Result := R[1, 1];
end;

function UiW(const R: TDERect): Single;
begin
  Result := UiR(R) - UiL(R);
end;

function UiH(const R: TDERect): Single;
begin
  Result := UiB(R) - UiT(R);
end;

function UiMid(const R: TDERect): TVec2;
begin
  Result := Vec2((UiL(R) + UiR(R)) * 0.5, (UiT(R) + UiB(R)) * 0.5);
end;

function UiInset(const R: TDERect; const ADx, ADy: Single): TDERect;
begin
  Result := RectV2(UiL(R) + ADx, UiT(R) + ADy, UiR(R) - ADx, UiB(R) - ADy);
end;

function UiOffset(const R: TDERect; const ADx, ADy: Single): TDERect;
begin
  Result := RectV2(UiL(R) + ADx, UiT(R) + ADy, UiR(R) + ADx, UiB(R) + ADy);
end;

function UiHit(const R: TDERect; const X, Y: Single): Boolean;
begin
  Result := (X >= UiL(R)) and (X <= UiR(R)) and (Y >= UiT(R)) and (Y <= UiB(R));
end;

{ --------------------------------- text ----------------------------------- }

function UiFit(const D: TDrawEngine; const S: string; const ASize: TDEFloat;
  const AMaxW: TDEFloat): string;
var
  Cut: Integer;
  Siz: TDEVec;
begin
  Result := S;
  if (S = '') or (AMaxW <= 0) then
      Exit;
  Siz := D.GetTextSize(S, ASize);
  if Siz[0] <= AMaxW then
      Exit;

  { Shorten until the widest prefix that still fits with a trailing "..." does
    fit.  Linear from the full length down: a label is a few dozen characters,
    so a binary search would save nothing measurable. }
  Cut := Length(S);
  while Cut > 0 do
    begin
      Siz := D.GetTextSize(Copy(S, 1, Cut) + '...', ASize);
      if Siz[0] <= AMaxW then
          Break;
      Dec(Cut);
    end;
  if Cut <= 0 then
      Result := ''
  else
      Result := Copy(S, 1, Cut) + '...';
end;

function UiText(const D: TDrawEngine; const S: string; const ASize: TDEFloat;
  const R: TDERect; const C: TDEColor; const AAlign: TuiAlign): Single;
var
  Txt: string;
  W: Single;
  X: Single;
  Siz: TDEVec;
begin
  Txt := UiFit(D, S, ASize, UiW(R));
  Siz := D.GetTextSize(Txt, ASize);
  W := Siz[0];
  case AAlign of
    uaCenter: X := UiL(R) + (UiW(R) - W) * 0.5;
    uaRight: X := UiR(R) - W;
  else
    X := UiL(R);
  end;
  if Txt <> '' then
      D.DrawText(Txt, ASize, RectV2(X, UiT(R), X + W + ASize, UiB(R)), C, False);
  Result := W;
end;

function UiSigned(const V: Double; const ADigits: string): string;
begin
  Result := FormatFloat('+' + ADigits + ';-' + ADigits, V);
end;

function UiKb(const ABytes: Int64): string;
begin
  if ABytes < 1024 then
      Result := Format('%d B', [ABytes])
  else if ABytes < 1024 * 1024 then
      Result := FormatFloat('0.0', ABytes / 1024) + ' KB'
  else
      Result := FormatFloat('0.00', ABytes / (1024 * 1024)) + ' MB';
end;

procedure UiRule(const D: TDrawEngine; const X1, Y, X2: Single; const C: TDEColor);
begin
  D.DrawLine(Vec2(X1, Y), Vec2(X2, Y), C, 1);
end;

procedure UiPanel(const D: TDrawEngine; const R: TDERect; const T: TuiTheme;
  const ATitle: string);
begin
  D.FillBox(R, T.Panel);
  D.DrawBox(R, T.Line, 1);
  if ATitle <> '' then
      UiText(D, ATitle, 10, RectV2(UiL(R) + 10, UiT(R) + 6, UiR(R) - 10, UiT(R) + 20),
        T.InkFaint, uaLeft);
end;

{ -------------------------------- theme ----------------------------------- }

class function TuiTheme.Dark: TuiTheme;
begin
  Result.Bg := DEColor(0.043, 0.051, 0.071, 1);
  Result.Panel := DEColor(0.070, 0.082, 0.108, 1);
  Result.PanelAlt := DEColor(0.086, 0.100, 0.130, 1);
  Result.PanelHot := DEColor(0.120, 0.140, 0.180, 1);
  Result.Line := DEColor(0.150, 0.180, 0.230, 1);
  Result.Ink := DEColor(0.950, 0.970, 1.000, 1);
  Result.InkDim := DEColor(0.620, 0.700, 0.800, 1);
  Result.InkFaint := DEColor(0.380, 0.450, 0.540, 1);
  Result.Accent := DEColor(0.280, 0.850, 0.800, 1);
  Result.AccentSoft := DEColor(0.180, 0.420, 0.450, 1);
  Result.Good := DEColor(0.420, 0.880, 0.620, 1);
  Result.Bad := DEColor(0.950, 0.400, 0.420, 1);
  Result.Warn := DEColor(0.980, 0.820, 0.450, 1);
end;

{ -------------------------------- button ---------------------------------- }

constructor TuiButton.Create(const ARect: TDERect; const ALabel: string;
  AKind: TuiButtonKind);
begin
  inherited Create;
  FRect := ARect;
  FLabel := ALabel;
  FKind := AKind;
  FEnabled := True;
end;

function TuiButton.Contains(X, Y: Single): Boolean;
begin
  Result := FEnabled and UiHit(FRect, X, Y);
end;

procedure TuiButton.Draw(const D: TDrawEngine; const T: TuiTheme);
var
  Fill, Edge, Ink: TDEColor;
  Base, Val_: Single;
begin
  Val_ := 0;
  Fill := T.Panel;
  Edge := T.Line;
  Ink := T.InkDim;

  if not FEnabled then
    begin
      Fill := T.Panel;
      Edge := T.Line;
      Ink := T.InkFaint;
    end
  else
    case FKind of
      bkPrimary:
        begin
          Fill := T.AccentSoft;
          Edge := T.Accent;
          Ink := T.Ink;
        end;
      bkWarn:
        begin
          Fill := DEColor(0.28, 0.11, 0.13, 1);
          Edge := T.Bad;
          Ink := DEColor(0.98, 0.80, 0.80, 1);
        end;
      bkToggle:
        begin
          if FToggled then
            begin
              Fill := T.AccentSoft;
              Edge := T.Accent;
              Ink := T.Ink;
            end
          else
            begin
              Fill := T.Panel;
              Edge := T.Line;
              Ink := T.InkDim;
            end;
        end;
    else
      begin
        Fill := T.Panel;
        Edge := T.Line;
        Ink := T.InkDim;
      end;
    end;

  if FHot and FEnabled then
    begin
      Fill := T.PanelHot;
      Ink := T.Ink;
    end;
  if FDown and FCaptured then
      Edge := T.Accent;

  D.FillBox(FRect, Fill);
  D.DrawBox(FRect, Edge, 1);
  UiText(D, FLabel, 12, UiInset(FRect, 8, 0), Ink, uaCenter);

  { A toggle carries its own state dot, so "off" is visible without reading. }
  if FKind = bkToggle then
    begin
      Base := UiL(FRect) + 9;
      if FToggled then
          D.FillEllipse(RectV2(Base - 3.5, UiMid(FRect)[1] - 3.5, Base + 3.5,
            UiMid(FRect)[1] + 3.5), T.Accent)
      else
          D.FillEllipse(RectV2(Base - 3.5, UiMid(FRect)[1] - 3.5, Base + 3.5,
            UiMid(FRect)[1] + 3.5), T.Line);
    end;
end;

function TuiButton.MouseMove(X, Y: Single): Boolean;
var
  Was: Boolean;
begin
  Was := FHot;
  FHot := Contains(X, Y);
  Result := Was <> FHot;
end;

function TuiButton.MouseDown(X, Y: Single): Boolean;
begin
  Result := False;
  if not Contains(X, Y) then
      Exit;
  FDown := True;
  FCaptured := True;
  Result := True;
end;

function TuiButton.MouseUp(X, Y: Single): Boolean;
begin
  Result := False;
  if not FCaptured then
      Exit;
  FCaptured := False;
  FDown := False;
  Result := True;
  if Contains(X, Y) then
    begin
      if FKind = bkToggle then
          FToggled := not FToggled;
      if Assigned(FOnClick) then
          FOnClick();
    end;
end;

{ -------------------------------- slider ---------------------------------- }

constructor TuiSlider.Create(const ARect: TDERect; const ALabel: string;
  AMin, AMax: Single; AStep: Single; AIsInt: Boolean);
begin
  inherited Create;
  FRect := ARect;
  FLabel := ALabel;
  FMin := AMin;
  FMax := AMax;
  FStep := AStep;
  FIsInt := AIsInt;
  FEnabled := True;
  FValue := AMin;
end;

function TuiSlider.Value_At(X: Single): Single;
var
  L, R, T: Single;
begin
  { The usable track is inset so the knob never hangs over the edge. }
  L := UiL(FRect) + 14;
  R := UiR(FRect) - 14;
  if R <= L then
      Exit(FMin);
  T := EnsureRange((X - L) / (R - L), 0, 1);
  Result := FMin + (FMax - FMin) * T;
  if FStep > 0 then
      Result := FMin + Round((Result - FMin) / FStep) * FStep;
  if FIsInt then
      Result := Round(Result);
  Result := EnsureRange(Result, FMin, FMax);
end;

procedure TuiSlider.Set_Value(const AValue: Single);
var
  V: Single;
begin
  V := EnsureRange(AValue, FMin, FMax);
  if FStep > 0 then
      V := FMin + Round((V - FMin) / FStep) * FStep;
  if FIsInt then
      V := Round(V);
  V := EnsureRange(V, FMin, FMax);
  if FValue = V then
      Exit;
  FValue := V;
  if Assigned(FOnChange) then
      FOnChange();
end;

function TuiSlider.Contains(X, Y: Single): Boolean;
begin
  Result := FEnabled and UiHit(FRect, X, Y);
end;

procedure TuiSlider.Draw(const D: TDrawEngine; const T: TuiTheme);
var
  TrackL, TrackR, TrackY, Cyp, KnobX: Single;
  Txt: string;
  Frac: Single;
  C: TDEColor;
begin
  if FMax = FMin then
      Frac := 0
  else
      Frac := (FValue - FMin) / (FMax - FMin);

  TrackL := UiL(FRect) + 14;
  TrackR := UiR(FRect) - 14;
  Cyp := UiT(FRect) + 30;
  KnobX := TrackL + (TrackR - TrackL) * Frac;

  C := T.InkDim;
  if FEnabled and (FHot or FDragging) then
      C := T.Ink;

  UiText(D, FLabel + '   ' + FormatFloat(UiDigits(FIsInt), FValue), 11,
    RectV2(UiL(FRect), UiT(FRect) + 2, UiR(FRect), UiT(FRect) + 18), C, uaLeft);

  D.FillBox(RectV2(TrackL, Cyp - 1.5, TrackR, Cyp + 1.5), T.Line);
  if FEnabled then
      D.FillBox(RectV2(TrackL, Cyp - 1.5, Max(TrackL, KnobX), Cyp + 1.5), T.AccentSoft);
  if FEnabled then
      C := T.Accent
  else
      C := T.Line;
  D.FillEllipse(RectV2(KnobX - 6, Cyp - 6, KnobX + 6, Cyp + 6), C);
  if FHot or FDragging then
      C := T.Ink
  else
      C := T.Bg;
  D.DrawEllipse(RectV2(KnobX - 6, Cyp - 6, KnobX + 6, Cyp + 6), C);

  { The range, printed at both ends, so the slider needs no separate legend. }
  Txt := FormatFloat(UiDigits(FIsInt), FMin);
  UiText(D, Txt, 9, RectV2(TrackL, UiT(FRect) + 18, TrackL + 60, UiT(FRect) + 32),
    T.InkFaint, uaLeft);
  Txt := FormatFloat(UiDigits(FIsInt), FMax);
  UiText(D, Txt, 9, RectV2(TrackR - 60, UiT(FRect) + 18, TrackR, UiT(FRect) + 32),
    T.InkFaint, uaRight);
end;

function TuiSlider.MouseMove(X, Y: Single): Boolean;
begin
  Result := False;
  if FDragging then
    begin
      { Drag capture: a pointer that has left the rect still steers the value,
        which is what makes a slider usable with a fast hand. }
      Set_Value(Value_At(X));
      Exit(True);
    end;
  FHot := Contains(X, Y);
end;

function TuiSlider.MouseDown(X, Y: Single): Boolean;
begin
  Result := False;
  if not Contains(X, Y) then
      Exit;
  FDragging := True;
  Set_Value(Value_At(X));
  Result := True;
end;

function TuiSlider.MouseUp(X, Y: Single): Boolean;
begin
  Result := FDragging;
  FDragging := False;
end;

procedure TuiSlider.Nudge(const ADirection: Integer);
var
  S: Single;
begin
  if not FEnabled then
      Exit;
  if FStep > 0 then
      S := FStep
  else if FIsInt then
      S := 1
  else
      S := (FMax - FMin) / 100;
  Set_Value(FValue + S * ADirection);
end;

{ --------------------------------- tabs ----------------------------------- }

constructor TuiTabs.Create(const ARect: TDERect; const ALabels: array of string);
var
  I: Integer;
begin
  inherited Create;
  FRect := ARect;
  FLabels := TStringList.Create;
  for I := Low(ALabels) to High(ALabels) do
      FLabels.Add(ALabels[I]);
  FIndex := 0;
  FHot := -1;
end;

destructor TuiTabs.Destroy;
begin
  FLabels.Free;
  inherited Destroy;
end;

function TuiTabs.Tab_Rect(const AIndex: Integer): TDERect;
var
  N: Integer;
  W: Single;
begin
  N := Max(1, FLabels.Count);
  W := UiW(FRect) / N;
  Result := RectV2(UiL(FRect) + W * AIndex, UiT(FRect), UiL(FRect) + W * (AIndex + 1),
    UiB(FRect));
end;

procedure TuiTabs.Draw(const D: TDrawEngine; const T: TuiTheme);
var
  I: Integer;
  R: TDERect;
  Ink: TDEColor;
begin
  D.FillBox(FRect, T.Panel);
  D.DrawBox(FRect, T.Line, 1);
  for I := 0 to FLabels.Count - 1 do
    begin
      R := Tab_Rect(I);
      if I = FIndex then
        begin
          D.FillBox(UiInset(R, 4, 4), T.AccentSoft);
          Ink := T.Ink;
        end
      else if I = FHot then
          Ink := T.InkDim
      else
          Ink := T.InkFaint;
      UiText(D, FLabels[I], 12, UiInset(R, 8, 0), Ink, uaCenter);
    end;
end;

function TuiTabs.Contains(X, Y: Single): Boolean;
begin
  Result := UiHit(FRect, X, Y);
end;

function TuiTabs.MouseMove(X, Y: Single): Boolean;
var
  I, Was: Integer;
  R: TDERect;
begin
  Was := FHot;
  FHot := -1;
  if Contains(X, Y) then
      for I := 0 to FLabels.Count - 1 do
        begin
          R := Tab_Rect(I);
          if UiHit(R, X, Y) then
              FHot := I;
        end;
  Result := Was <> FHot;
end;

function TuiTabs.MouseDown(X, Y: Single): Boolean;
var
  I: Integer;
  R: TDERect;
begin
  Result := False;
  if not Contains(X, Y) then
      Exit;
  for I := 0 to FLabels.Count - 1 do
    begin
      R := Tab_Rect(I);
      if UiHit(R, X, Y) then
        begin
          if I <> FIndex then
            begin
              FIndex := I;
              if Assigned(FOnChange) then
                  FOnChange();
            end;
          Exit(True);
        end;
    end;
end;

function TuiTabs.MouseUp(X, Y: Single): Boolean;
begin
  Result := False;
end;

function UiDigits(const AIsInt: Boolean): string;
begin
  if AIsInt then
      Result := '0'
  else
      Result := '0.00';
end;

end.
