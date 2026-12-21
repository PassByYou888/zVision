unit _904_SeekIndexFMX.Scene;

{
  THE PAGE  (FMX, adaptive)
  ========================

  Everything on screen is drawn by TDrawEngine straight into the paint box
  canvas through TDrawEngineInterface_FMX: no off screen page, no second blit,
  no mapping a mouse position back through a scale factor. One Render() call
  lays the page out from whatever size the control has, then draws it, and the
  same call produces the 1600 x 900 PNG in the unattended run - so the still and
  the live window cannot disagree about layout, only about size.

  Two consequences worth stating, because they are the point of this rewrite:

    * every rectangle comes from the control size, so resizing the window
      re-lays the page out instead of stretching a picture of it;
    * a click is hit tested in the same coordinates the page was drawn in, so
      there is no scale factor to get wrong and no one frame lag between the
      click and the selection.

  Thumbnails arrive as TMRaster, which the FMX backend cannot texture directly,
  so they are converted once each into an FMX TBitmap and cached by frame
  number: ten keyframes and the selected frame, not three hundred.
}

interface

uses
  System.SysUtils, System.Classes, System.Math, System.Types, System.UITypes,
  System.StrUtils, System.Generics.Collections,
  FMX.Graphics,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine, Z.DrawEngine.FMX,
  _904_SeekIndexFMX.Engine;

const
  SHEET_CELLS = 12;

type
  { What the page is doing right now, so the header and the panels agree. }
  TPageMode = (pmLoading, pmLive, pmEmpty, pmHelp);

  TSeekScene = class
  private
    FLab: TPB_Lab;
    FSel: Integer;
    FHover_Cell: Integer;
    FHover_Time: Boolean;
    FMode: TPageMode;
    FSource_Text: string;
    FNote: string;
    FCache: TDictionary<Integer, TBitmap>;
    FScale: Single;

    FHeader, FFooter: TDERect;
    FIndex, FSel_Card, FSheet, FTime, FLog, FCert, FGop: TDERect;
    FCell: array [0 .. SHEET_CELLS - 1] of TDERect;
    FCell_Key: array [0 .. SHEET_CELLS - 1] of Integer;
    FCell_Count: Integer;
    FBars: TDERect;

    function S(const V: Single): Single; inline;
    function Tile_Bitmap(AFrame: Integer): TBitmap;
    procedure Drop_Cache;
    procedure Layout(const W, H: Single);
    procedure Draw_Header(Eng: TDrawEngine; const W, H: Single);
    procedure Draw_Footer(Eng: TDrawEngine; const W, H: Single);
    procedure Draw_Card(Eng: TDrawEngine; const R: TDERect; const ATitle: string;
      AAccent: TDEColor);
    procedure Draw_Index(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Selected(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Sheet(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Timeline(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Log(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Cert(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Gop(Eng: TDrawEngine; const R: TDERect);
    procedure Draw_Progress(Eng: TDrawEngine);
    procedure Draw_Empty(Eng: TDrawEngine);
    procedure Draw_Guide(Eng: TDrawEngine; const W, H: Single);
  public
    constructor Create;
    destructor Destroy; override;

    { Adopts a lab; the thumbnail cache belongs to the old one. }
    procedure Set_Lab(ALab: TPB_Lab);
    procedure Render(Eng: TDrawEngine; const W, H: Single);

    { Hit tests in page coordinates, which are control coordinates. }
    function Hit_Cell(X, Y: Single): Integer;      // frame number, -1 for none
    function Hit_Timeline(X, Y: Single): Integer;  // frame number, -1 for none

    property Lab: TPB_Lab read FLab;
    property Sel: Integer read FSel write FSel;
    property Hover_Cell: Integer read FHover_Cell write FHover_Cell;
    property Hover_Time: Boolean read FHover_Time write FHover_Time;
    property Mode: TPageMode read FMode write FMode;
    property Note_Text: string read FNote write FNote;
  end;

implementation

const
  SHEET_COLS = 4;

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

constructor TSeekScene.Create;
begin
  inherited Create;
  FCache := TDictionary<Integer, TBitmap>.Create;
  FSel := 0;
  FHover_Cell := -1;
  FMode := pmLoading;
  FScale := 1;
end;

destructor TSeekScene.Destroy;
begin
  Drop_Cache;
  FCache.Free;
  inherited Destroy;
end;

procedure TSeekScene.Drop_Cache;
var
  B: TBitmap;
begin
  for B in FCache.Values do
      B.Free;
  FCache.Clear;
end;

procedure TSeekScene.Set_Lab(ALab: TPB_Lab);
begin
  Drop_Cache;
  FLab := ALab;
  FSel := 0;
  FMode := pmLoading;
end;

function TSeekScene.S(const V: Single): Single;
begin
  Result := V * FScale;
end;

{ One conversion per frame number, kept until the clip changes. The raster
  belongs to the lab and is 192 x 108; the bitmap is what the FMX backend can
  put on the glass. }
function TSeekScene.Tile_Bitmap(AFrame: Integer): TBitmap;
var
  R: TMRaster;
begin
  Result := nil;
  if (FLab = nil) or (AFrame < 0) then
      exit;
  if FCache.TryGetValue(AFrame, Result) then
      exit;
  R := FLab.Thumb(AFrame);
  if (R = nil) or (R.Width <= 0) or (R.Height <= 0) then
    begin
      Result := nil;
      exit;
    end;
  Result := TBitmap.Create;
  MemoryBitmapToBitmap(R, Result);
  FCache.Add(AFrame, Result);
end;

{ ---------------------------------------------------------------- layout }

procedure TSeekScene.Layout(const W, H: Single);
var
  Pad, Gap, Head_H, Foot_H, Top, Bot, Body, Cols, LW, MW, RW, X0, X1, X2, X3, X4, X5: Single;
begin
  Pad := S(14);
  Gap := S(10);
  Head_H := S(92);
  Foot_H := S(30);
  Top := Head_H + S(6);
  Bot := H - Foot_H - S(8);
  Body := Max(S(240), Bot - Top);

  FHeader := RectV2(0, 0, W, Head_H);
  FFooter := RectV2(Pad, Bot + S(4), W - Pad, H - S(6));

  Cols := Max(S(600), W - 2 * Pad - 2 * Gap);
  LW := Cols * 0.255;
  MW := Cols * 0.455;
  RW := Cols - LW - MW;

  X0 := Pad;
  X1 := X0 + LW;
  X2 := X1 + Gap;
  X3 := X2 + MW;
  X4 := X3 + Gap;
  X5 := X4 + RW;

  FIndex := RectV2(X0, Top, X1, Top + Body * 0.56);
  FSel_Card := RectV2(X0, FIndex[1, 1] + Gap, X1, Top + Body);
  FSheet := RectV2(X2, Top, X3, Top + Body * 0.50);
  FTime := RectV2(X2, FSheet[1, 1] + Gap, X3, Top + Body * 0.70);
  FLog := RectV2(X2, FTime[1, 1] + Gap, X3, Top + Body);
  FCert := RectV2(X4, Top, X5, Top + Body * 0.58);
  FGop := RectV2(X4, FCert[1, 1] + Gap, X5, Top + Body);

  { Fills FCell / FCell_Key / FCell_Count for the current keyframe count and the
    card the grid has to fit in. Called from Draw_Sheet, which is the only
    consumer, and again by the hit test through the same path. }
end;

function TSeekScene.Hit_Cell(X, Y: Single): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to FCell_Count - 1 do
    if (X >= FCell[i][0, 0]) and (X <= FCell[i][1, 0]) and (Y >= FCell[i][0, 1]) and
      (Y <= FCell[i][1, 1]) then
        exit(FCell_Key[i]);
end;

function TSeekScene.Hit_Timeline(X, Y: Single): Integer;
var
  n: Integer;
  Span: Single;
begin
  Result := -1;
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
      exit;
  if (X < FBars[0, 0]) or (X > FBars[1, 0]) or (Y < FBars[0, 1]) or (Y > FBars[1, 1]) then
      exit;
  n := FLab.Frame_Count;
  Span := FBars[1, 0] - FBars[0, 0];
  Result := Clamp_I(Trunc((X - FBars[0, 0]) / Max(1, Span) * n), 0, n - 1);
end;

{ ---------------------------------------------------------------- chips }

procedure TSeekScene.Draw_Card(Eng: TDrawEngine; const R: TDERect;
  const ATitle: string; AAccent: TDEColor);
begin
  Eng.FillBox(R, DEColor(0.082, 0.098, 0.130, 1));
  Eng.FillBox(RectV2(R[0, 0], R[0, 1], R[1, 0], R[0, 1] + Max(2, S(3))), AAccent);
  Eng.DrawText(ATitle, S(10),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(11), R[1, 0] - S(10), R[0, 1] + S(28)),
    DEColor(0.55, 0.63, 0.74, 1), False);
end;

procedure TSeekScene.Draw_Header(Eng: TDrawEngine; const W, H: Single);
var
  Teal, Ink, Dim, Faint, Amber, Green, Red: TDEColor;
  Ok: Boolean;
  Verdict: string;
  Done, Total: Integer;
begin
  Teal := DEColor(0.35, 0.85, 0.80, 1);
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.60, 0.68, 0.79, 1);
  Faint := DEColor(0.40, 0.47, 0.57, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);
  Green := DEColor(0.45, 0.88, 0.55, 1);
  Red := DEColor(1.0, 0.42, 0.40, 1);

  Eng.DrawText('RANDOM ACCESS  /  SEEK CERTIFICATION', S(11),
    RectV2(S(14), S(12), W * 0.6, S(30)), Teal, False);
  Eng.DrawText('Seek to any frame, land on that frame', S(26),
    RectV2(S(14), S(28), W * 0.72, S(72)), Ink, False);

  if FMode = pmLoading then
    begin
      Done := 0;
      Total := 0;
      if FLab <> nil then
        begin
          Done := FLab.Progress_Done;
          Total := FLab.Progress_Total;
        end;
      if (FLab <> nil) and (FLab.Stage = pbCertifying) then
          Verdict := Format('seeking  %d / %d', [Done, Total])
      else
          Verdict := Format('scanning  %d / %d', [Done, Total]);
      Eng.DrawText(Verdict, S(13),
        RectV2(W * 0.52, S(30), W - S(16), S(52)), Amber, False);
    end
  else if FLab <> nil then
    begin
      Ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
      if Ok then
        begin
          Eng.DrawText('EVERY SEEK LANDED ON ITS FRAME', S(12),
            RectV2(W * 0.5, S(30), W - S(16), S(50)), Green, False);
          Eng.DrawText(Format('%d / %d tested', [FLab.Matched, FLab.Certified]), S(11),
            RectV2(W * 0.5, S(50), W - S(16), S(68)), Dim, False);
        end
      else
        begin
          Eng.DrawText(Format('%d MISMATCH', [FLab.Certified - FLab.Matched]), S(13),
            RectV2(W * 0.5, S(30), W - S(16), S(52)), Red, False);
        end;
    end;

  if FNote <> '' then
      Eng.DrawText(FNote, S(11), RectV2(S(14), S(72), W - S(16), S(90)), Teal, False)
  else
      Eng.DrawText(FSource_Text, S(11), RectV2(S(14), S(72), W - S(16), S(90)), Faint, False);

  Eng.DrawLine(Vec2(S(14), S(92)), Vec2(W - S(14), S(92)), DEColor(0.14, 0.18, 0.24, 1), 1);
  Draw_Progress(Eng);
end;

{ The bar under the header exists only while there is work left. It is fed from
  the lab's own counters, so it cannot tick when nothing is being done. }
procedure TSeekScene.Draw_Progress(Eng: TDrawEngine);
var
  R: TDERect;
  Frac: Single;
begin
  if (FMode <> pmLoading) or (FLab = nil) then
      exit;
  if (FLab.Progress_Total <= 0) then
      exit;
  Frac := FLab.Progress_Done / FLab.Progress_Total;
  Frac := EnsureRange(Frac, 0, 1);
  R := RectV2(S(14), S(96), (FHeader[1, 0] - S(14)), S(100));
  Eng.FillBox(R, DEColor(0.10, 0.12, 0.16, 1));
  Eng.FillBox(RectV2(R[0, 0], R[0, 1], R[0, 0] + (R[1, 0] - R[0, 0]) * Frac, R[1, 1]),
    DEColor(0.35, 0.85, 0.80, 1));
end;

procedure TSeekScene.Draw_Footer(Eng: TDrawEngine; const W, H: Single);
begin
  Eng.FillBox(FFooter, DEColor(0.066, 0.080, 0.104, 1));
  Eng.DrawText('click a tile or the timeline  |  LEFT / RIGHT or wheel: one frame  |  ' +
    'N / P: one keyframe  |  HOME / END  |  O open   R rescan   S save  |  F1 guide',
    S(9.5), RectV2(FFooter[0, 0] + S(10), FFooter[0, 1] + S(4),
    FFooter[1, 0] - S(10), FFooter[1, 1] - S(2)), DEColor(0.62, 0.70, 0.81, 1), False);
end;

{ ---------------------------------------------------------------- panels }

procedure TSeekScene.Draw_Index(Eng: TDrawEngine; const R: TDERect);
var
  Dim, Faint, Ink, Amber, Teal: TDEColor;
  i, K, Rows, Y, Gop, Sel_Key, Key_Frame: Integer;
  Rec: TPB_Frame_Rec;
begin
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Ink := DEColor(0.90, 0.94, 1.0, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);

  Draw_Card(Eng, R, 'KEYFRAME INDEX', Amber);
  if FLab = nil then
      exit;
  Eng.DrawText('the frames a seek can land on', S(9),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - S(10), R[0, 1] + S(42)), Faint, False);

  K := FLab.Key_Count;
  Rows := Trunc((R[1, 1] - R[0, 1] - S(58)) / S(21));
  Rows := Clamp_I(Rows, 1, 14);
  Sel_Key := 0;
  for i := 0 to K - 1 do
    if FLab.Key_Frame(i) <= FSel then
        Sel_Key := i;

  for i := 0 to Min(K, Rows) - 1 do
    begin
      Key_Frame := FLab.Key_Frame(i);
      Rec := FLab.Frame_Rec(Key_Frame);
      Y := Trunc(R[0, 1] + S(46) + i * S(21));
      if i = Sel_Key then
          Eng.FillBox(RectV2(R[0, 0] + S(6), Y - S(2), R[1, 0] - S(6), Y + S(19)),
            DEColor(0.14, 0.18, 0.24, 1));
      Eng.DrawText(Format('%.2d', [i + 1]), S(9),
        RectV2(R[0, 0] + S(16), Y, R[0, 0] + S(36), Y + S(18)), Faint, False);
      Eng.DrawText(FormatFloat('0.000', Rec.Time) + ' s', S(11),
        RectV2(R[0, 0] + S(44), Y - S(1), R[0, 0] + S(140), Y + S(17)), Ink, False);
      Eng.DrawText(Format('f %d', [Key_Frame]), S(11),
        RectV2(R[0, 0] + S(150), Y - S(1), R[0, 0] + S(232), Y + S(17)), Dim, False);
      if i + 1 < K then
          Gop := FLab.Key_Frame(i + 1) - Key_Frame
      else
          Gop := FLab.Frame_Count - Key_Frame;
      Eng.DrawText(Format('+%d', [Gop]), S(11),
        RectV2(R[0, 0] + S(244), Y - S(1), R[0, 0] + S(292), Y + S(17)), Faint, False);
      Eng.DrawText('I', S(11),
        RectV2(R[0, 0] + S(306), Y - S(1), R[1, 0] - S(12), Y + S(17)), Amber, False);
    end;

  if K > Rows then
      Eng.DrawText(Format('+ %d more', [K - Rows]), S(9),
        RectV2(R[0, 0] + S(14), R[1, 1] - S(38), R[1, 0] - S(10), R[1, 1] - S(26)), Teal, False)
  else if K = 0 then
      Eng.DrawText('no keyframe flagged (yet)', S(10),
        RectV2(R[0, 0] + S(14), R[1, 1] - S(38), R[1, 0] - S(10), R[1, 1] - S(26)), Faint, False);

  Eng.DrawText(Format('%d keyframes in %d frames', [K, FLab.Frame_Count]), S(9),
    RectV2(R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - S(10), R[1, 1] - S(8)), Faint, False);
end;

procedure TSeekScene.Draw_Selected(Eng: TDrawEngine; const R: TDERect);
var
  Ink, Dim, Faint, Amber, Teal, Red, Vc: TDEColor;
  Rec: TPB_Frame_Rec;
  Si: Integer;
  SRec: TPB_Seek_Rec;
  B: TBitmap;
  Pw, Ph, Dw, Dh, Dx, Dy, X0, Y0, Py: Single;
  Verdict: string;
  Type_Ch: Char;
begin
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);
  Red := DEColor(1.0, 0.42, 0.40, 1);

  Draw_Card(Eng, R, 'SELECTED FRAME', Teal);
  if (FLab = nil) or (FLab.Frame_Count <= 0) then
    begin
      Eng.DrawText('waiting for the first picture', S(11),
        RectV2(R[0, 0] + S(14), R[0, 1] + S(44), R[1, 0] - S(14), R[0, 1] + S(64)), Faint, False);
      exit;
    end;

  Rec := FLab.Frame_Rec(FSel);
  X0 := R[0, 0] + S(14);
  Y0 := R[0, 1] + S(40);
  Pw := R[1, 0] - R[0, 0] - S(28);
  Ph := Pw * 9 / 16;

  B := Tile_Bitmap(FSel);
  if B <> nil then
    begin
      if B.Width / Max(1, B.Height) > Pw / Ph then
        begin
          Dw := Pw;
          Dh := Pw * B.Height / Max(1, B.Width);
        end
      else
        begin
          Dh := Ph;
          Dw := Ph * B.Width / Max(1, B.Height);
        end;
      Dx := X0 + (Pw - Dw) / 2;
      Dy := Y0 + (Ph - Dh) / 2;
      Eng.DrawPicture(B, RectV2(0, 0, B.Width, B.Height), RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
    end;
  Eng.DrawBox(RectV2(X0, Y0, X0 + Pw, Y0 + Ph), DEColor(0.24, 0.30, 0.40, 1), Max(1, S(1)));

  Py := Y0 + Ph + S(8);
  case Rec.Pic of
    1: Type_Ch := 'I';
    2: Type_Ch := 'P';
    3: Type_Ch := 'B';
  else
    Type_Ch := '?';
  end;
  Eng.DrawText(Format('FRAME %d    T %s s    TYPE %s    KEY %s',
    [FSel, FormatFloat('0.000', Rec.Time), Type_Ch,
    IfThen(Rec.Key, 'yes', 'no')]), S(11),
    RectV2(X0, Py, R[1, 0] - S(14), Py + S(15)), Ink, False);

  if Rec.Key then
      Vc := Amber
  else
      Vc := Dim;
  Eng.DrawText('LUMA SUM  ' + PB_K(Rec.Luma), S(11),
    RectV2(X0, Py + S(20), R[1, 0] - S(14), Py + S(35)), Vc, False);

  Si := FLab.Seek_Index_Of(FSel);
  if Si >= 0 then
    begin
      SRec := FLab.Seek_Rec(Si);
      if SRec.Match then
        begin
          Verdict := Format('SEEK TEST  match  %.1f ms', [SRec.Ms]);
          Vc := DEColor(0.45, 0.88, 0.55, 1);
        end
      else
        begin
          Verdict := Format('SEEK TEST  MISMATCH  delta %s', [PB_K(SRec.Got - SRec.Want)]);
          Vc := Red;
        end;
    end
  else
    begin
      Verdict := 'SEEK TEST  not tested yet';
      Vc := Faint;
    end;
  Eng.DrawText(Verdict, S(11),
    RectV2(X0, Py + S(40), R[1, 0] - S(14), Py + S(55)), Vc, False);
end;

procedure TSeekScene.Draw_Sheet(Eng: TDrawEngine; const R: TDERect);
var
  Teal, Faint, Dim, Amber: TDEColor;
  I, K, Key, Row, Col, Idx, Cols, Rows: Integer;
  Cw, Ch, Gx, Gy, X0, Y0, Avail_W, Avail_H: Single;
  Cell: TDERect;
  B: TBitmap;
  Rec: TPB_Frame_Rec;
  Sel_Key: Integer;
begin
  Teal := DEColor(0.35, 0.85, 0.80, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);

  Draw_Card(Eng, R, 'CONTACT SHEET', Teal);
  FCell_Count := 0;
  if FLab = nil then
      exit;
  Eng.DrawText('one tile per keyframe, taken from the scan - no second decode', S(9),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - S(10), R[0, 1] + S(42)), Faint, False);

  K := Min(FLab.Key_Count, SHEET_CELLS);
  Cols := SHEET_COLS;
  if K <= 3 then
      Cols := Max(1, K)
  else if K <= 6 then
      Cols := 3
  else if K <= 8 then
      Cols := 4;
  if Cols < 1 then
      Cols := 1;
  Rows := Max(1, (K + Cols - 1) div Cols);

  Gx := S(10);
  Gy := S(22);
  X0 := R[0, 0] + S(14);
  Y0 := R[0, 1] + S(48);
  Avail_W := (R[1, 0] - S(10)) - X0;
  Avail_H := (R[1, 1] - S(30)) - Y0;

  Cw := (Avail_W - Gx * (Cols - 1)) / Cols;
  Ch := Cw * 9 / 16;
  { If the 16:9 tiles would be taller than the card has room for, the width
    follows the height instead of the tiles being drawn over the footer line. }
  if Ch * Rows + Gy * (Rows - 1) > Avail_H then
    begin
      Ch := Max(S(20), (Avail_H - Gy * (Rows - 1)) / Rows);
      Cw := Ch * 16 / 9;
    end;

  Sel_Key := 0;
  for I := 0 to FLab.Key_Count - 1 do
    if FLab.Key_Frame(I) <= FSel then
        Sel_Key := I;

  for I := 0 to SHEET_CELLS - 1 do
    begin
      Row := I div Cols;
      Col := I mod Cols;
      if Row >= Rows then
          Break;
      Cell := RectV2(X0 + Col * (Cw + Gx), Y0 + Row * (Ch + Gy),
        X0 + Col * (Cw + Gx) + Cw, Y0 + Row * (Ch + Gy) + Ch);
      FCell[I] := Cell;
      FCell_Key[I] := -1;
      Eng.FillBox(Cell, DEColor(0.055, 0.066, 0.088, 1));

      if I < K then
        begin
          Key := FLab.Key_Frame(I);
          FCell_Key[I] := Key;
          Inc(FCell_Count);
          B := Tile_Bitmap(Key);
          if B <> nil then
              Eng.DrawPicture(B, RectV2(0, 0, B.Width, B.Height), Cell, 1.0);
          if I = Sel_Key then
              Eng.DrawBox(Cell, Amber, Max(2, S(2)))
          else if I = FHover_Cell then
              Eng.DrawBox(Cell, DEColor(0.55, 0.85, 0.95, 1), Max(2, S(2)))
          else
              Eng.DrawBox(Cell, DEColor(0.20, 0.25, 0.33, 1), 1);
          Rec := FLab.Frame_Rec(Key);
          Eng.DrawText(Format('%.2d   f %d   %s s', [I + 1, Key,
            FormatFloat('0.000', Rec.Time)]), S(8.5),
            RectV2(Cell[0, 0], Cell[1, 1] + S(2), Cell[1, 0], Cell[1, 1] + S(15)),
            Dim, False);
        end
      else
          Eng.DrawDotLineBox(Cell, DEColor(0.16, 0.20, 0.27, 1), 1);
    end;

  if FLab.Thumbs_Kept then
      Idx := FLab.Frame_Count
  else
      Idx := 0;
  Eng.DrawText(Format('%d keyframes  /  selected f %d  /  %d thumbnails',
    [FLab.Key_Count, FSel, Idx]), S(9),
    RectV2(R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - S(10), R[1, 1] - S(6)), Faint, False);
end;

procedure TSeekScene.Draw_Timeline(Eng: TDrawEngine; const R: TDERect);
var
  Teal, Faint, Ink, Dim, Amber: TDEColor;
  I, N: Integer;
  Bx0, Bw, Px, X, Base, Hgt: Single;
  Rec: TPB_Frame_Rec;
  Hover: Integer;
begin
  Teal := DEColor(0.35, 0.85, 0.80, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);

  Draw_Card(Eng, R, 'TIMELINE', Teal);
  if FLab = nil then
      exit;
  Eng.DrawText('bar height is picture type; amber is a keyframe', S(9),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(28), R[1, 0] - S(120), R[0, 1] + S(42)), Faint, False);
  Eng.DrawText('I', S(9), RectV2(R[1, 0] - S(110), R[0, 1] + S(28), R[1, 0] - S(96), R[0, 1] + S(42)), Amber, False);
  Eng.DrawText('P', S(9), RectV2(R[1, 0] - S(84), R[0, 1] + S(28), R[1, 0] - S(70), R[0, 1] + S(42)), Dim, False);
  Eng.DrawText('B', S(9), RectV2(R[1, 0] - S(58), R[0, 1] + S(28), R[1, 0] - S(44), R[0, 1] + S(42)), Faint, False);

  N := FLab.Frame_Count;
  Bx0 := R[0, 0] + S(14);
  Bw := R[1, 0] - R[0, 0] - S(28);
  Base := R[0, 1] + S(96);
  if Base > R[1, 1] - S(18) then
      Base := R[1, 1] - S(18);
  FBars := RectV2(Bx0, Base - S(46), Bx0 + Bw, Base + S(6));

  Eng.FillBox(RectV2(Bx0, Base - S(46), Bx0 + Bw, Base), DEColor(0.055, 0.066, 0.088, 1));
  if N > 0 then
    begin
      Px := Bw / N;
      for I := 0 to N - 1 do
        begin
          Rec := FLab.Frame_Rec(I);
          if Rec.Key then
            begin
              Hgt := S(38);
              Eng.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base), Amber);
            end
          else if Rec.Pic = 3 then
            begin
              Hgt := S(10);
              Eng.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base),
                DEColor(0.26, 0.32, 0.42, 1));
            end
          else
            begin
              Hgt := S(20);
              Eng.FillBox(RectV2(Bx0 + I * Px, Base - Hgt, Bx0 + (I + 1) * Px - 0.4, Base),
                DEColor(0.42, 0.62, 0.62, 1));
            end;
        end;
      if FHover_Time then
        begin
          Hover := Clamp_I(FLab.Frame_Count div 2, 0, N - 1);
          Eng.DrawLine(Vec2(Bx0 + (Hover + 0.5) * Px, Base - S(46)),
            Vec2(Bx0 + (Hover + 0.5) * Px, Base + S(4)),
            DEColor(0.35, 0.55, 0.75, 1), Max(1, S(1)));
        end;
      X := Bx0 + (FSel + 0.5) * Px;
      Eng.DrawLine(Vec2(X, Base - S(46)), Vec2(X, Base + S(4)), Ink, Max(1, S(2)));
      Eng.FillBox(RectV2(X - S(3), Base - S(50), X + S(3), Base - S(44)), Ink);
    end;
  Eng.DrawLine(Vec2(Bx0, Base), Vec2(Bx0 + Bw, Base), DEColor(0.24, 0.30, 0.40, 1), 1);

  Eng.DrawText('0.000 s', S(8.5),
    RectV2(Bx0, Base + S(4), Bx0 + S(90), Base + S(16)), Faint, False);
  Eng.DrawText(FormatFloat('0.000', FLab.Duration) + ' s', S(8.5),
    RectV2(Bx0 + Bw - S(90), Base + S(4), Bx0 + Bw, Base + S(16)), Faint, False);
  Eng.DrawText(Format('selected f %d at %s s', [FSel, FormatFloat('0.000', FLab.Frame_Rec(FSel).Time)]),
    S(9.5), RectV2(Bx0 + S(110), Base + S(4), Bx0 + Bw - S(100), Base + S(16)), Ink, False);
end;

procedure TSeekScene.Draw_Log(Eng: TDrawEngine; const R: TDERect);
var
  Dim, Faint: TDEColor;
  I, N0, J, Rows: Integer;
  Txt: string;
begin
  Dim := DEColor(0.60, 0.68, 0.78, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Draw_Card(Eng, R, 'RUN LOG', DEColor(0.40, 0.55, 0.75, 1));
  if (FLab = nil) or (FLab.Log_Lines = nil) then
      exit;
  Rows := Trunc((R[1, 1] - R[0, 1] - S(52)) / S(13));
  Rows := Clamp_I(Rows, 1, 12);
  N0 := Max(0, FLab.Log_Lines.Count - Rows);
  J := 0;
  for I := N0 to FLab.Log_Lines.Count - 1 do
    begin
      Txt := FLab.Log_Lines[I];
      if Length(Txt) > 116 then
          Txt := Copy(Txt, 1, 116);
      Eng.DrawText(Txt, S(9),
        RectV2(R[0, 0] + S(14), R[0, 1] + S(32) + J * S(13), R[1, 0] - S(10),
        R[0, 1] + S(45) + J * S(13)), Dim, False);
      Inc(J);
    end;
end;

procedure TSeekScene.Draw_Cert(Eng: TDrawEngine; const R: TDERect);
var
  Ink, Dim, Faint, Green, Red, Teal, Verdict_C, Row_C: TDEColor;
  I, Si, N, Rows: Integer;
  SRec: TPB_Seek_Rec;
  Y: Single;
  Ok: Boolean;
  Line: string;
begin
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Green := DEColor(0.45, 0.88, 0.55, 1);
  Red := DEColor(1.0, 0.42, 0.40, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);

  Draw_Card(Eng, R, 'CERTIFICATION', Green);
  if FLab = nil then
      exit;

  Ok := (FLab.Certified > 0) and (FLab.Matched = FLab.Certified);
  if Ok then
      Verdict_C := Green
  else
      Verdict_C := Red;
  Eng.DrawText(Format('%d / %d', [FLab.Matched, FLab.Certified]), S(38),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(32), R[1, 0] - S(14), R[0, 1] + S(84)),
    Verdict_C, False);
  Eng.DrawText('seek requests that returned their own frame', S(9),
    RectV2(R[0, 0] + S(14), R[0, 1] + S(84), R[1, 0] - S(14), R[0, 1] + S(98)), Faint, False);

  Y := R[0, 1] + S(106);
  Eng.DrawText('MISMATCH', S(8.5), RectV2(R[0, 0] + S(14), Y, R[0, 0] + S(170), Y + S(11)), Faint, False);
  Eng.DrawText(Format('%d', [FLab.Certified - FLab.Matched]), S(13),
    RectV2(R[0, 0] + S(14), Y + S(10), R[0, 0] + S(170), Y + S(31)), Verdict_C, False);
  Eng.DrawText('MAX LUMA DELTA', S(8.5),
    RectV2(R[0, 0] + S(180), Y, R[1, 0] - S(14), Y + S(11)), Faint, False);
  Eng.DrawText(PB_K(FLab.Max_Delta), S(13),
    RectV2(R[0, 0] + S(180), Y + S(10), R[1, 0] - S(14), Y + S(31)), Ink, False);

  Y := Y + S(36);
  Eng.DrawText('AVG SEEK', S(8.5), RectV2(R[0, 0] + S(14), Y, R[0, 0] + S(170), Y + S(11)), Faint, False);
  Eng.DrawText(FormatFloat('0.0', FLab.Avg_Ms) + ' ms', S(13),
    RectV2(R[0, 0] + S(14), Y + S(10), R[0, 0] + S(170), Y + S(31)), Teal, False);
  Eng.DrawText('MIN / MAX', S(8.5), RectV2(R[0, 0] + S(180), Y, R[1, 0] - S(14), Y + S(11)), Faint, False);
  Eng.DrawText(Format('%s / %s ms', [FormatFloat('0.0', FLab.Min_Ms),
    FormatFloat('0.0', FLab.Max_Ms)]), S(12),
    RectV2(R[0, 0] + S(180), Y + S(10), R[1, 0] - S(14), Y + S(31)), Dim, False);

  Y := Y + S(42);
  Eng.DrawLine(Vec2(R[0, 0] + S(14), Y), Vec2(R[1, 0] - S(14), Y), DEColor(0.16, 0.20, 0.27, 1), 1);
  Y := Y + S(7);
  Eng.DrawText('FRAME    WANT            GOT             MS     RESULT', S(8.5),
    RectV2(R[0, 0] + S(14), Y, R[1, 0] - S(14), Y + S(11)), Faint, False);

  Si := FLab.Seek_Index_Of(FSel);
  if Si < 0 then
      Si := 0;
  Rows := Trunc((R[1, 1] - Y - S(24)) / S(16));
  Rows := Clamp_I(Rows, 1, 10);
  N := Min(Rows, FLab.Certified);
  for I := 0 to N - 1 do
    begin
      if Si + I >= FLab.Certified then
          Break;
      SRec := FLab.Seek_Rec(Si + I);
      if SRec.Match then
          Row_C := Dim
      else
          Row_C := Red;
      Y := Y + S(16);
      Line := Format('f %-5d %-15s %-15s %5.1f  %s',
        [SRec.Target, PB_K(SRec.Want), PB_K(SRec.Got), SRec.Ms,
        IfThen(SRec.Match, 'landed', 'OFF')]);
      Eng.DrawText(Line, S(9), RectV2(R[0, 0] + S(14), Y, R[1, 0] - S(14), Y + S(14)),
        Row_C, False);
    end;
  if FLab.Certified > Si + N then
      Eng.DrawText(Format('+ %d more tested', [FLab.Certified - Si - N]), S(8.5),
        RectV2(R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - S(14), R[1, 1] - S(6)), Faint, False)
  else if FLab.Certified = 0 then
      Eng.DrawText('the certifying pass has not started', S(9),
        RectV2(R[0, 0] + S(14), R[1, 1] - S(20), R[1, 0] - S(14), R[1, 1] - S(6)), Faint, False);
end;

procedure TSeekScene.Draw_Gop(Eng: TDrawEngine; const R: TDERect);
var
  Ink, Dim, Faint, Teal, Amber: TDEColor;
  Y: Single;

  procedure Row(const ALabel, AValue: string; AC: TDEColor);
  begin
    Eng.DrawText(ALabel, S(8.5), RectV2(R[0, 0] + S(14), Y, R[0, 0] + S(180), Y + S(11)), Faint, False);
    Eng.DrawText(AValue, S(11.5), RectV2(R[0, 0] + S(14), Y + S(9), R[1, 0] - S(14), Y + S(29)), AC, False);
    Y := Y + S(33);
  end;

begin
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.58, 0.66, 0.77, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);

  Draw_Card(Eng, R, 'GOP SHAPE', Amber);
  if FLab = nil then
      exit;
  Y := R[0, 1] + S(38);

  Row('KEYFRAMES', Format('%d of %d frames', [FLab.Key_Count, FLab.Frame_Count]), Amber);
  Row('GOP  MIN / AVG / MAX', Format('%d  /  %.1f  /  %d',
    [FLab.GOP_Min, FLab.GOP_Avg, FLab.GOP_Max]), Ink);
  Row('DECLARED / SCANNED', Format('%d  /  %d', [FLab.Declared_Frames, FLab.Frame_Count]), Dim);
  Row('DURATION  /  FPS', Format('%s s  /  %.2f', [FormatFloat('0.000', FLab.Duration), FLab.FPS]), Dim);
  if Y + S(20) < R[1, 1] then
      Row('CODEC  /  FRAME SIZE', Format('%s  /  %dx%d',
        [FLab.Codec_Name, FLab.Frame_W, FLab.Frame_H]), Dim);
  if Y + S(20) < R[1, 1] then
      Row('THUMBNAILS', Format('%s',
        [IfThen(FLab.Thumbs_Kept, IntToStr(FLab.Frame_Count) + ' kept', 'not kept')]), Teal);
end;

{ ---------------------------------------------------------------- states }

procedure TSeekScene.Draw_Empty(Eng: TDrawEngine);
var
  R: TDERect;
  Ink, Dim, Faint, Amber, Teal: TDEColor;
begin
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.62, 0.70, 0.81, 1);
  Faint := DEColor(0.38, 0.45, 0.55, 1);
  Amber := DEColor(1.0, 0.72, 0.30, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);

  R := RectV2(FSheet[0, 0] - S(40), FSheet[0, 1] + S(60), FCert[1, 0] + S(20), FSheet[0, 1] + S(330));
  Eng.FillBox(R, DEColor(0.070, 0.085, 0.113, 1));
  Eng.DrawBox(R, Amber, Max(2, S(2)));
  Eng.DrawText('NO CLIP LOADED', S(22),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(20), R[1, 0] - S(24), R[0, 1] + S(54)), Amber, False);
  Eng.DrawText('The window is live and every panel is drawn - there is just nothing to certify.',
    S(11), RectV2(R[0, 0] + S(24), R[0, 1] + S(60), R[1, 0] - S(24), R[0, 1] + S(80)), Ink, False);
  Eng.DrawText('LOOKED FOR', S(8.5),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(96), R[1, 0] - S(24), R[0, 1] + S(108)), Faint, False);
  Eng.DrawText(FSource_Text, S(11),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(110), R[1, 0] - S(24), R[0, 1] + S(130)), Dim, False);
  Eng.DrawText('1    press O and pick a clip', S(13),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(152), R[1, 0] - S(24), R[0, 1] + S(172)), Ink, False);
  Eng.DrawText('2    or pass --media=<file>, absolute or relative to wherever you stand', S(13),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(180), R[1, 0] - S(24), R[0, 1] + S(200)), Ink, False);
  Eng.DrawText('3    or run tools\make_fixture.ps1, which builds the clips this demo was made for', S(13),
    RectV2(R[0, 0] + S(24), R[0, 1] + S(208), R[1, 0] - S(24), R[0, 1] + S(228)), Ink, False);
  Eng.DrawText('F1   the full guide', S(11),
    RectV2(R[0, 0] + S(24), R[1, 1] - S(30), R[1, 0] - S(24), R[1, 1] - S(10)), Teal, False);
end;

procedure TSeekScene.Draw_Guide(Eng: TDrawEngine; const W, H: Single);
var
  Ink, Dim, Faint, Teal: TDEColor;
  R: TDERect;
  YL, YR, XL, XR, WL, WR: Single;

  procedure Ln(const Txt: string; ASize: Single; AC: TDEColor; AGap: Single);
  begin
    Eng.DrawText(Txt, ASize, RectV2(XL, YL, XL + WL, YL + ASize + S(8)), AC, False);
    YL := YL + AGap;
  end;

  procedure LnR(const Txt: string; ASize: Single; AC: TDEColor; AGap: Single);
  begin
    Eng.DrawText(Txt, ASize, RectV2(XR, YR, XR + WR, YR + ASize + S(8)), AC, False);
    YR := YR + AGap;
  end;

begin
  Ink := DEColor(0.95, 0.97, 1.0, 1);
  Dim := DEColor(0.62, 0.70, 0.81, 1);
  Faint := DEColor(0.44, 0.52, 0.62, 1);
  Teal := DEColor(0.35, 0.85, 0.80, 1);

  Eng.FillBox(RectV2(0, 0, W, H), DEColor(0.020, 0.026, 0.038, 1));
  R := RectV2(S(40), S(30), W - S(40), S(30) + S(600));
  Eng.FillBox(R, DEColor(0.062, 0.076, 0.102, 1));
  Eng.DrawBox(R, Teal, Max(2, S(2)));

  Eng.DrawText('HOW TO READ THIS PAGE', S(19),
    RectV2(R[0, 0] + S(30), R[0, 1] + S(20), R[1, 0] - S(220), R[0, 1] + S(50)), Ink, False);
  Eng.DrawText('F1 or ESC closes this', S(11),
    RectV2(R[1, 0] - S(220), R[0, 1] + S(26), R[1, 0] - S(30), R[0, 1] + S(46)), Teal, False);
  Eng.DrawLine(Vec2(R[0, 0] + S(30), R[0, 1] + S(60)), Vec2(R[1, 0] - S(30), R[0, 1] + S(60)),
    DEColor(0.16, 0.20, 0.27, 1), 1);

  XL := R[0, 0] + S(30);
  WL := (R[1, 0] - R[0, 0]) * 0.46;
  XR := R[0, 0] + (R[1, 0] - R[0, 0]) * 0.52;
  WR := WL;
  YL := R[0, 1] + S(74);
  YR := YL;

  Ln('WHAT THIS IS', S(12), Teal, S(22));
  Ln('Every seek here is one question: when the player is asked for frame 47,', S(10), Ink, S(15));
  Ln('does it hand back frame 47 - or frame 30, the last keyframe, and hope', S(10), Ink, S(15));
  Ln('nobody looks?', S(10), Ink, S(15));
  YL := YL + S(6);
  Ln('A seek that returns the wrong picture does not look broken; it shows up', S(10), Dim, S(15));
  Ln('months later as a one frame flash in a render. So the clip is decoded', S(10), Dim, S(15));
  Ln('once, in order, and the luma sum of every frame is kept as truth. Then', S(10), Dim, S(15));
  Ln('every frame is asked for by its own timestamp and compared with it.', S(10), Dim, S(15));
  YL := YL + S(10);

  Ln('HOW TO DRIVE IT', S(12), Teal, S(22));
  Ln('click a tile or the timeline      select that frame', S(10), Ink, S(16));
  Ln('LEFT / RIGHT, or the wheel        one frame', S(10), Ink, S(16));
  Ln('N / P                             one keyframe', S(10), Ink, S(16));
  Ln('HOME / END                        first / last frame', S(10), Ink, S(16));
  Ln('O  R  S                  open, rescan, save <exe>_screen.png', S(10), Ink, S(16));
  Ln('F1 / ESC                          this panel', S(10), Ink, S(16));
  YL := YL + S(10);

  Ln('READING THE VERDICT', S(12), Teal, S(22));
  Ln('"300 / 300" with MAX LUMA DELTA 0 means every seek came back with the', S(10), Dim, S(15));
  Ln('frame it asked for. A non zero delta means a wrong picture even when the', S(10), Dim, S(15));
  Ln('count looks green: the delta is summed over the luma plane, so one frame', S(10), Dim, S(15));
  Ln('of slip moves it by tens of thousands.', S(10), Dim, S(15));

  LnR('THE SEVEN PANELS', S(12), Teal, S(22));
  LnR('KEYFRAME INDEX   the frames a seek can land on, and the distance onward', S(9.5), Dim, S(14));
  LnR('SELECTED FRAME   your frame: type, luma, and its own seek verdict', S(9.5), Dim, S(14));
  LnR('CONTACT SHEET    the keyframes as pictures - click one', S(9.5), Dim, S(14));
  LnR('TIMELINE         amber keyframe, tall P, short B; white column is the pick', S(9.5), Dim, S(14));
  LnR('RUN LOG          the lines <exe>_run.log carries', S(9.5), Dim, S(14));
  LnR('CERTIFICATION    how many seeks landed, and the last rows in a table', S(9.5), Dim, S(14));
  LnR('GOP SHAPE        spacing, declared vs scanned frames, codec, fps', S(9.5), Dim, S(14));
  YR := YR + S(10);

  LnR('WHY IT IS THE HARD PART', S(12), Teal, S(22));
  LnR('Only the first frame of a GOP is stored whole; every frame after it is a', S(10), Dim, S(15));
  LnR('difference. Ask for one of those and the reader must go back to the', S(10), Dim, S(15));
  LnR('keyframe and decode forward, dropping the frames in between. Drop one', S(10), Dim, S(15));
  LnR('too many or one too few and the picture is merely plausible.', S(10), Dim, S(15));
  YR := YR + S(10);

  LnR('THIS BUILD', S(12), Teal, S(22));
  LnR('Drawn by Z.DrawEngine through TDrawEngineInterface_FMX: every rectangle', S(10), Faint, S(15));
  LnR('comes from the control size, so resizing re-lays out rather than scaling', S(10), Faint, S(15));
  LnR('a picture, and a click is hit tested in the coordinates it was drawn in.', S(10), Faint, S(15));
end;

{ ---------------------------------------------------------------- render }

procedure TSeekScene.Render(Eng: TDrawEngine; const W, H: Single);
var
  Grid_Color: TDEColor;
  X: Single;
begin
  FScale := EnsureRange(Min(W / 1500, H / 860), 0.62, 1.5);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, W, H), DEColor(0.043, 0.051, 0.071, 1));

  Grid_Color := DEColor(0.062, 0.074, 0.098, 1);
  X := 0;
  while X < W do
    begin
      Eng.DrawLine(Vec2(X, 0), Vec2(X, H), Grid_Color, 1);
      Eng.DrawLine(Vec2(0, X * H / W), Vec2(W, X * H / W), Grid_Color, 1);
      X := X + S(40);
    end;

  Layout(W, H);

  if FMode = pmHelp then
    begin
      Draw_Guide(Eng, W, H);
      exit;
    end;

  Draw_Header(Eng, W, H);
  Draw_Index(Eng, FIndex);
  Draw_Selected(Eng, FSel_Card);
  Draw_Sheet(Eng, FSheet);
  Draw_Timeline(Eng, FTime);
  Draw_Log(Eng, FLog);
  Draw_Cert(Eng, FCert);
  Draw_Gop(Eng, FGop);
  Draw_Footer(Eng, W, H);
  if FMode = pmEmpty then
      Draw_Empty(Eng);
end;

end.
