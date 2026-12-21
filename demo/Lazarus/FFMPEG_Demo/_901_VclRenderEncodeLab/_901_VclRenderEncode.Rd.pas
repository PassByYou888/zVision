unit _901_VclRenderEncode.Rd;

{ Port note: dialect and RTL unit names only; the maths is untouched. }
{$MODE DELPHI}{$H+}

{
  RATE-DISTORTION MATHS FOR THE RENDER/ENCODE LAB
  ==============================================

  One implementation, two callers: the report page draws the curves the numbers
  came from, and the interactive window recomputes the same numbers when a run
  finishes.  Two copies of this would eventually disagree, and a comparison tool
  whose two faces quote different BD-rates is worse than no comparison at all.

  THE METHOD
  ----------
  Each lane's sweep is a set of (quality in dB, log10 kbit/s) points.  The
  Bjontegaard delta rate integrates the difference between two interpolated
  curves over the quality interval the two curves actually share, so a lane
  measured over a wider or narrower QP range is not rewarded for its range.
  Piecewise linear rather than the cubic fit the reference method uses: with a
  handful of points a cubic can overshoot and report a number that was never
  measured, while a straight line between two measured points cannot.

  Rates live in the log domain because that is where a constant ratio of
  bitrate is a constant offset, which is what makes an average of the
  difference mean anything.

  RANGE DEPENDENCE
  ---------------
  With the seven point sweep the two halves of one sweep disagree by tens of
  points, so a caller that quotes a single percentage is quoting a property of
  the interval, not of the encoders.  Collect_Curve_Range exists for that
  reason: callers are expected to run it over both halves and report the span.
}

interface

uses
  SysUtils, Math,
  _901_VclRenderEncode.Lanes;

type
  { One point of one lane's curve: quality in dB, cost as the base ten logarithm
    of the bitrate. }
  TRdPoint = record
    Db: Double;
    LogRate: Double;
  end;

  TRdCurve = record
    Count: Integer;
    Points: array [0 .. 15] of TRdPoint;
  end;

{ Bitrate in kbit/s: bytes per frame times frames per second, over a thousand. }
function Lane_Kbps(const ALane: TLaneResult; const AFrames, AFps: Integer): Double;

function Collect_Curve_Range(const ASweep: array of TSweepRow; const ALane,
  AFrames, AFps, AFrom, ATo: Integer): TRdCurve;
function Collect_Curve(const ASweep: array of TSweepRow; const ALane, AFrames,
  AFps: Integer): TRdCurve;

{ log10(bitrate) at a given quality, linear between neighbouring points. }
function Rate_At(const ACurve: TRdCurve; const ADb: Double): Double;

{ Percent more bitrate B needs than A at equal quality; AValid is False when the
  two curves do not share at least 0.5 dB of quality. }
function Bd_Rate_Percent(const A, B: TRdCurve; out AValid: Boolean): Double;

implementation

function Lane_Kbps(const ALane: TLaneResult; const AFrames, AFps: Integer): Double;
begin
  if (ALane.Bytes <= 0) or (AFrames <= 0) or (AFps <= 0) then
      Exit(0);
  Result := ALane.Bytes * 8 / (AFrames / AFps) / 1000;
end;

function Collect_Curve_Range(const ASweep: array of TSweepRow; const ALane,
  AFrames, AFps, AFrom, ATo: Integer): TRdCurve;
var
  i, j: Integer;
  v: Double;
  t: TRdPoint;
begin
  Result.Count := 0;
  for i := Max(0, AFrom) to Min(ATo, High(ASweep)) do
    begin
      if Result.Count > High(Result.Points) then
          Break;
      v := Lane_Kbps(ASweep[i].Lanes[ALane], AFrames, AFps);
      if (v <= 0) or (ASweep[i].Lanes[ALane].PsnrYuv <= 0) then
          Continue;
      Result.Points[Result.Count].Db := ASweep[i].Lanes[ALane].PsnrYuv;
      Result.Points[Result.Count].LogRate := Log10(v);
      Inc(Result.Count);
    end;
  { Ascending quality, so interpolation is a walk in one direction.  Insertion
    sort: seven points at most, and it keeps the record free of managed fields. }
  for i := 1 to Result.Count - 1 do
    begin
      t := Result.Points[i];
      j := i - 1;
      while (j >= 0) and (Result.Points[j].Db > t.Db) do
        begin
          Result.Points[j + 1] := Result.Points[j];
          Dec(j);
        end;
      Result.Points[j + 1] := t;
    end;
end;

function Collect_Curve(const ASweep: array of TSweepRow; const ALane, AFrames,
  AFps: Integer): TRdCurve;
begin
  Result := Collect_Curve_Range(ASweep, ALane, AFrames, AFps, 0, High(ASweep));
end;

function Rate_At(const ACurve: TRdCurve; const ADb: Double): Double;
var
  i: Integer;
  d: Double;
begin
  if ACurve.Count = 0 then
      Exit(0);
  if ADb <= ACurve.Points[0].Db then
      Exit(ACurve.Points[0].LogRate);
  if ADb >= ACurve.Points[ACurve.Count - 1].Db then
      Exit(ACurve.Points[ACurve.Count - 1].LogRate);
  for i := 0 to ACurve.Count - 2 do
      if (ADb >= ACurve.Points[i].Db) and (ADb <= ACurve.Points[i + 1].Db) then
        begin
          d := ACurve.Points[i + 1].Db - ACurve.Points[i].Db;
          if d <= 0 then
              Exit(ACurve.Points[i].LogRate);
          Exit(ACurve.Points[i].LogRate + (ADb - ACurve.Points[i].Db) / d *
            (ACurve.Points[i + 1].LogRate - ACurve.Points[i].LogRate));
        end;
  Result := ACurve.Points[ACurve.Count - 1].LogRate;
end;

function Bd_Rate_Percent(const A, B: TRdCurve; out AValid: Boolean): Double;
const
  SAMPLES = 100;
var
  lo, hi, db, sum: Double;
  i: Integer;
begin
  AValid := False;
  Result := 0;
  if (A.Count < 2) or (B.Count < 2) then
      Exit;
  lo := Max(A.Points[0].Db, B.Points[0].Db);
  hi := Min(A.Points[A.Count - 1].Db, B.Points[B.Count - 1].Db);
  if hi - lo < 0.5 then
      Exit;
  sum := 0;
  for i := 0 to SAMPLES do
    begin
      db := lo + (hi - lo) * i / SAMPLES;
      sum := sum + (Rate_At(B, db) - Rate_At(A, db));
    end;
  AValid := True;
  Result := (Power(10, sum / (SAMPLES + 1)) - 1) * 100;
end;

end.
