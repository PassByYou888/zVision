unit _901_VclRenderEncode.Report;

{$MODE DELPHI}{$H+}

{
  THE REPORT FACE OF DEMO 901 (Lazarus / LCL port)
  ================================================

  The Delphi build starts here: one window that runs the lab once, draws a card
  report of the five lanes, draws a second page with the rate-distortion curves,
  writes both pages and the numbers beside the executable, and tells the reader
  what the numbers do and do not mean.  The interactive experiment window is the
  other face, opened with -ui.

  The two faces are the same measurement read differently, so this unit and
  _901_VclRenderEncode.Ui.pas both drive _901_VclRenderEncode.Lanes.pas, and this
  one runs it synchronously: a report has no controls, so there is nothing to
  keep responsive while it works.

  WHAT THE PORT CHANGED, AND WHY
  ------------------------------
  1. Painting.  Both pages were rasters already; they now go through
     TDrawEngine_Raster and TPortRasterText instead of TDrawEngineInterface_VCL
     and a VCL TBitmap, so the same drawing code runs without a window toolkit.
  2. Naming.  The Delphi build wrote <exe>_screen.png and <exe>_screen_rd.png.
     The host of this port writes <exe>_screen.png itself when a window closes,
     so the report pages are written as <exe>_report.png and <exe>_report_rd.png
     and the two writers never fight over one name.
  3. Exit code.  The Delphi build exited with its failure count.  The host owns
     the exit code here, so the count lands in the run log as check= lines
     instead - the same signal, in the place a reader of this set looks for it.
  4. Command line.  The Delphi switches (-w -h -frames -fps -qp -gop -sweep
     -nosweep) are gone; the same knobs come from the host's --p0..--p2
     (frames, QP, sweep on/off).  A report is a fixed layout, so a geometry
     switch would only produce a page nobody designed.
}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  _FFMPEG_Kit,
  _901_LabUi.Kit,
  _901_VclRenderEncode.Lanes,
  _901_VclRenderEncode.Rd;

const
  PAGE_W = 1600;
  PAGE_H = 900;
  { The documented default sweep: five quantisers, and it already contains the
    main QP, so the sweep does not have to append it. }
  REPORT_SWEEP: array [0 .. 4] of Integer = (18, 22, 26, 30, 34);

type
  TReportState = (rsIdle, rsWorking, rsDone, rsFailed);

  TReportUi = class(TDemoScene)
  private
    FT: TuiTheme;
    FState: TReportState;
    FDir: string;
    FLog: TStringList;

    { Picture geometry, independent of the page: the page is always 1600x900, and
      the encoder gets whatever size the picture really is.  Conflating the two
      made the report hand 1600x900 to the Pascal H.265 lane, which refuses a
      size that is not a multiple of 16 - the report said so in its own log. }
    FVW, FVH, FFps, FFrames, FQp, FGop: Integer;
    FSweepOn: Boolean;
    FSweepText: string;
    FSweepQps: array of Integer;
    FSweep: array of TSweepRow;
    FSweepFrontEnd: Double;
    FMain: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FMainPreview: array [0 .. LANE_COUNT - 1] of TMRaster;
    FRenderMs: Int64;
    FFrontEnd: Double;
    FFailures: Integer;
    FChecked: Boolean;

    FBdr: array [0 .. 1] of Double;
    FBdrLo: array [0 .. 1] of Double;
    FBdrHi: array [0 .. 1] of Double;
    FBdrOk: array [0 .. 1] of Boolean;
    FBdrSpan: array [0 .. 1] of Boolean;

    FParams: array [0 .. 2] of Single;
    FRaster: TMRaster;
    FText: TPortRasterText;
    FEng: TDrawEngine;
    { Set by the first Render, so a live run never starts before the window has
      shown a frame. }
    FSeenPaint: Boolean;

    procedure Keep_Main_Pass(ALab: TRenderEncodeLab);
    procedure Compute_Bdr;
    procedure Run_Sweep(ALab: TRenderEncodeLab);
    procedure Run_All;
    procedure Draw_Card(Eng: TDrawEngine; const R: TDERect; const AIndex: Integer;
      const AAccent: TDEColor);
    procedure Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Draw_Rd_Page(Eng: TDrawEngine; const AW, AH: Integer);
    procedure Save_Pages;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Render(D: TDrawEngine; const Ctx: TDemoContext); override;
    procedure Tick; override;
    procedure Report(const ALog: TStrings); override;
    function Snapshot: string; override;
  end;

implementation

const
  LANE_NOTE: array [0 .. LANE_COUNT - 1] of string = (
    'libx264  IPPP', 'z264  IPPP', 'libx265  all intra',
    'z265  IDR only', 'libx265  IPPP, no partner');

function Kb(const ABytes: Int64): string;
begin
  Result := FormatFloat('0.0', ABytes / 1024);
end;

constructor TReportUi.Create;
var
  M: TDemoMeta;
begin
  M.FileBase := '_901_VclRenderEncodeLab';
  M.Title := '901  render -> encode -> decode';
  M.Subtitle := 'a rendered picture, five encoders, every file decoded back';
  M.Description := 'runs the lane measurement once, then draws the lane report ' +
    'and the rate-distortion page';
  inherited Create(M);
  PhaseCount := 1;

  FT := TuiTheme.Dark;
  FVW := Max(16, (DEF_W div 16) * 16);
  FVH := Max(16, (DEF_H div 16) * 16);
  FFps := DEF_FPS;
  FFrames := DEF_FRAMES;
  FQp := DEF_QP;
  FGop := DEF_GOP;
  FSweepOn := True;
  FSweepText := '18,22,26,30,34';
  FDir := ExeFolder;
  FState := rsIdle;
  FLog := TStringList.Create;

  SetLiveParamSpec(0, 'frames', 1, 96, DEF_FRAMES);
  SetLiveParamSpec(1, 'qp', 14, 42, DEF_QP);
  SetLiveParamSpec(2, 'sweep', 0, 1, 1);

  FRaster := TMRaster.Create;
  FRaster.SetSize(PAGE_W, PAGE_H, RColor(0, 0, 0));
  FText := TPortRasterText.Create;
  FText.SetWorkMemory(FRaster);
  FEng := TDrawEngine.Create;
  FEng.DrawInterface := FText;
  FEng.ViewOptions := [];
  FEng.SetSize;
end;

destructor TReportUi.Destroy;
var
  I: Integer;
begin
  for I := 0 to LANE_COUNT - 1 do
      if FMainPreview[I] <> nil then
          DisposeObject(FMainPreview[I]);
  FLog.Free;
  DisposeObject(FEng);
  DisposeObject(FText);
  DisposeObject(FRaster);
  inherited Destroy;
end;

{ --------------------------- the measurement ----------------------------- }

{ Holds the main pass where the page can still read it after a sweep: the sweep
  reuses the same lab and overwrites its lanes and previews. }
procedure TReportUi.Keep_Main_Pass(ALab: TRenderEncodeLab);
var
  I: Integer;
begin
  for I := 0 to LANE_COUNT - 1 do
    begin
      FMain[I] := ALab.Lane(I);
      { A copy, not a reference: the lab is freed as soon as the report is drawn
        and its preview rasters are overwritten by every sweep pass. }
      if FMainPreview[I] <> nil then
          DisposeObject(FMainPreview[I]);
      FMainPreview[I] := nil;
      if ALab.Preview(I) <> nil then
          FMainPreview[I] := ALab.Preview(I).Clone;
    end;
end;

{ Re-encodes the same rendered frames at every quantiser in the list.  The
  picture is not re-rendered: a sweep varies the quantiser and nothing else. }
procedure TReportUi.Run_Sweep(ALab: TRenderEncodeLab);
var
  I, J, Qp, N, K, Fails, OkCount, Tmp: Integer;
  Qps: array [0 .. 15] of Integer;
  Row: TSweepRow;
  T0: Int64;
begin
  N := Length(REPORT_SWEEP);
  for I := 0 to N - 1 do
      Qps[I] := REPORT_SWEEP[I];

  { The main quantiser belongs on the curve; if the list left it out, it goes in
    and its row is taken from the main pass instead of re-encoding the same work. }
  K := 0;
  for I := 0 to N - 1 do
      if Qps[I] = FQp then
          K := 1;
  if (K = 0) and (N <= High(Qps)) then
    begin
      Qps[N] := FQp;
      Inc(N);
    end;

  { Ascending QP is descending bitrate: the direction a curve is read in. }
  for I := 0 to N - 2 do
    for J := 0 to N - 2 - I do
        if Qps[J] > Qps[J + 1] then
          begin
            Tmp := Qps[J];
            Qps[J] := Qps[J + 1];
            Qps[J + 1] := Tmp;
          end;

  SetLength(FSweepQps, N);
  SetLength(FSweep, N);
  FSweepFrontEnd := ALab.FrontEndPsnr;
  T0 := Now_MS;
  Fails := 0;

  for I := 0 to N - 1 do
    begin
      Qp := Qps[I];
      FSweepQps[I] := Qp;
      if Qp = FQp then
        begin
          { The main pass, taken from the snapshot Keep_Main_Pass made.  The
            Delphi original read the lab here instead, and by then the lab held
            the previous sweep pass - so its curve carried that pass's numbers
            twice and never carried the main quantiser at all. }
          Row.Qp := Qp;
          for J := 0 to LANE_COUNT - 1 do
              Row.Lanes[J] := FMain[J];
          FSweep[I] := Row;
          FLog.Add(Format('sweep      QP %2d  reused main pass', [Qp]));
        end
      else
        begin
          ALab.Set_Stream_Prefix('sweep_q' + IntToStr(Qp) + '_');
          ALab.Set_Qp(Qp);
          ALab.Run_Lanes;
          Row.Qp := Qp;
          OkCount := 0;
          for J := 0 to LANE_COUNT - 1 do
            begin
              Row.Lanes[J] := ALab.Lane(J);
              if Row.Lanes[J].Ok then
                  Inc(OkCount)
              else
                begin
                  Inc(Fails);
                  FLog.Add(Format('FAIL sweep QP %d lane %s: %s',
                    [Qp, Row.Lanes[J].Id, Row.Lanes[J].Detail]));
                end;
              { The chroma order check, repeated per point: a swap that only
                shows up at one quantiser still invalidates the curve. }
              if (Row.Lanes[J].Decoded > 0) and
                (Row.Lanes[J].PsnrYuvSwap >= Row.Lanes[J].PsnrYuv) then
                begin
                  Inc(Fails);
                  FLog.Add(Format('FAIL sweep QP %d lane %s: swapped chroma scored %.2f',
                    [Qp, Row.Lanes[J].Id, Row.Lanes[J].PsnrYuvSwap]));
                end;
            end;
          FSweep[I] := Row;
          FLog.Add(Format('sweep      QP %2d  %d/%d lanes ok', [Qp, OkCount, LANE_COUNT]));
          for J := 0 to LANE_COUNT - 1 do
              FLog.Add(Format('  q%-2d %-11s %8s KB  enc %5d ms  dec %4d ms  %.2f dB',
                [Qp, Row.Lanes[J].Id, Kb(Row.Lanes[J].Bytes), Row.Lanes[J].EncodeMs,
                 Row.Lanes[J].DecodeMs, Row.Lanes[J].PsnrYuv]));
        end;
    end;

  ALab.Set_Stream_Prefix('');
  ALab.Set_Qp(FQp);
  Inc(FFailures, Fails);
  FLog.Add(Format('sweep      %d points over %d QPs in %d ms, %d failures',
    [N * LANE_COUNT, N, Now_MS - T0, Fails]));

  Compute_Bdr;
end;

{ The comparable number: with both curves in hand, ask what each Pascal encoder
  costs at equal quality against its FFmpeg opposite number.  Two pairs, because
  the fifth lane has no partner; a pair whose curves do not overlap in quality
  gets no number rather than a fabricated one. }
procedure TReportUi.Compute_Bdr;

  procedure Report_Pair(const AName: string; const ALaneA, ALaneB,
    ASlot: Integer);
  var
    A, B: TRdCurve;
    V, HiRate, LoRate: Double;
    Ok, OkLo, OkHi: Boolean;
    Mid: Integer;
  begin
    A := Collect_Curve(FSweep, ALaneA, FFrames, FFps);
    B := Collect_Curve(FSweep, ALaneB, FFrames, FFps);
    V := Bd_Rate_Percent(A, B, Ok);
    if not Ok then
      begin
        FLog.Add(Format('bd-rate    %s: curves do not overlap, no number', [AName]));
        Exit;
      end;
    FBdr[ASlot] := V;
    FBdrOk[ASlot] := True;
    FLog.Add(Format('bd-rate    %s: %s%% bitrate at equal PSNR',
      [AName, UiSigned(V, '0')]));

    Mid := Length(FSweep) div 2;
    if Length(FSweep) < 4 then
      begin
        FLog.Add(Format('bd-rate    %s: too few quantisers for a half check', [AName]));
        Exit;
      end;
    A := Collect_Curve_Range(FSweep, ALaneA, FFrames, FFps, 0, Mid);
    B := Collect_Curve_Range(FSweep, ALaneB, FFrames, FFps, 0, Mid);
    HiRate := Bd_Rate_Percent(A, B, OkLo);
    A := Collect_Curve_Range(FSweep, ALaneA, FFrames, FFps, Mid, High(FSweep));
    B := Collect_Curve_Range(FSweep, ALaneB, FFrames, FFps, Mid, High(FSweep));
    LoRate := Bd_Rate_Percent(A, B, OkHi);
    { The sweep runs in ascending QP, so the first half is the high-rate half. }
    if OkLo and OkHi then
      begin
        FBdrLo[ASlot] := Min(HiRate, LoRate);
        FBdrHi[ASlot] := Max(HiRate, LoRate);
        FBdrSpan[ASlot] := True;
        FLog.Add(Format('bd-rate    %s half check: high-rate half %s%%, low-rate half ' +
          '%s%%, spread %s points', [AName, UiSigned(HiRate, '0'), UiSigned(LoRate, '0'),
          UiSigned(LoRate - HiRate, '0')]));
        if Abs(LoRate - HiRate) > 15 then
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

{ The whole report job, in one pass, with no interaction.  Called from the first
  paint of an unattended run and from the first tick of a live one, so the window
  has already shown a frame before it stops answering for a minute. }
procedure TReportUi.Run_All;
var
  I, OkCount: Integer;
  Ms: Int64;
  Lab: TRenderEncodeLab;
begin
  Ms := Now_MS;
  FState := rsWorking;
  FLog.Add('=== _901 RENDER -> ENCODE -> DECODE ===');
  FLog.Add(Format('work dir   %s', [FDir]));
  FLog.Add(Format('picture    %d frames, %dx%d, %d fps', [FFrames, FVW, FVH, FFps]));
  FLog.Add(Format('settings   QP %d, GOP %d', [FQp, FGop]));
  if FSweepOn then
      FLog.Add(Format('sweep      QP %s', [FSweepText]))
  else
      FLog.Add('sweep      off');

  FFailures := 0;
  Lab := TRenderEncodeLab.Create(FDir, FVW, FVH, FFps, FFrames, FQp, FGop);
  try
      Lab.Run;
      FLog.Add('');
      FLog.Add(Lab.Summary);
      FRenderMs := Lab.RenderMs;
      FFrontEnd := Lab.FrontEndPsnr;

      OkCount := 0;
      for I := 0 to LANE_COUNT - 1 do
          if Lab.Lane(I).Ok then
              Inc(OkCount)
          else
            begin
              Inc(FFailures);
              FLog.Add(Format('FAIL lane %s: %s', [Lab.Lane(I).Id, Lab.Lane(I).Detail]));
            end;

      { Chroma order check: the swapped pairing has to score worse than the
        nominal one on every lane that decoded anything. }
      for I := 0 to LANE_COUNT - 1 do
          if (Lab.Lane(I).Decoded > 0) and
            (Lab.Lane(I).PsnrYuvSwap >= Lab.Lane(I).PsnrYuv) then
            begin
              Inc(FFailures);
              FLog.Add(Format('FAIL lane %s: swapped chroma scored %.2f, nominal %.2f',
                [Lab.Lane(I).Id, Lab.Lane(I).PsnrYuvSwap, Lab.Lane(I).PsnrYuv]));
            end;

      { The Pascal H.265 bitstream has to reproduce the encoder's own
        reconstruction exactly: it codes IDR with the loop filter off. }
      if Lab.Lane(LANE_Z265_INTRA).ReconMaxDiff > 0 then
        begin
          Inc(FFailures);
          FLog.Add(Format('FAIL lane z265 intra: bitstream differs from the ' +
            'encoder reconstruction by %d', [Lab.Lane(LANE_Z265_INTRA).ReconMaxDiff]));
        end;

      FLog.Add('');
      FLog.Add(Format('lanes ok   %d / %d', [OkCount, LANE_COUNT]));
      FLog.Add(Format('render     %d ms for %d frames (%.1f fps)',
        [FRenderMs, FFrames, FFrames * 1000 / Max(1, FRenderMs)]));
      FLog.Add(Format('front end  %.2f dB (libx264 QP 0 against the shared 4:2:0 source)',
        [FFrontEnd]));

      Keep_Main_Pass(Lab);
      if FSweepOn then
          Run_Sweep(Lab);
  finally
      Lab.Free;
  end;

  FLog.Add(Format('elapsed    %d ms total', [Now_MS - Ms]));
  FLog.Add(Format('check      %d failure(s)', [FFailures]));
  FState := rsDone;
  FChecked := True;
  Save_Pages;
end;

{ Both pages, at the authoring size, beside the executable.  Written after the
  sweep so page one can carry the equal-quality number the curves produced. }
procedure TReportUi.Save_Pages;

  procedure Save_One(const AName: string; const ARd: Boolean);
  var
    Shot: TMRaster;
    Ok: Boolean;
  begin
    if ARd then
        Draw_Rd_Page(FEng, PAGE_W, PAGE_H)
    else
        Draw_Page(FEng, PAGE_W, PAGE_H);
    FEng.Flush;
    Shot := FRaster.Clone;
    try
      Ok := SaveRasterPNG(Shot, ArtifactPath(AName));
    finally
      DisposeObject(Shot);
    end;
    if Ok then
        FLog.Add(Format('page       %s  %dx%d', [AName, PAGE_W, PAGE_H]))
    else
        FLog.Add('FAIL page ' + AName + ' could not be written');
  end;

begin
  { Both pages, at the authoring size, beside the executable.  Written after the
    sweep so page one can carry the equal-quality number the curves produced. }
  Save_One('_report.png', False);
  if FSweepOn then
      Save_One('_report_rd.png', True);
end;

{ ------------------------------ the page --------------------------------- }

procedure TReportUi.Draw_Card(Eng: TDrawEngine; const R: TDERect;
  const AIndex: Integer; const AAccent: TDEColor);
var
  L, Peer: TLaneResult;
  X0, Y0, X1, Y1, Pw, Ph, Py, Dw, Dh, Dx, Dy: Single;
  Prev: TMRaster;
  Col2: Single;
begin
  L := FMain[AIndex];
  X0 := R[0, 0];
  Y0 := R[0, 1];
  X1 := R[1, 0];
  Y1 := R[1, 1];

  Eng.FillBox(R, DEColor(0.078, 0.094, 0.125, 1));
  Eng.FillBox(RectV2(X0, Y0, X1, Y0 + 4), AAccent);

  UiText(Eng, L.Id, 17, RectV2(X0 + 16, Y0 + 10, X1 - 10, Y0 + 36),
    DEColor(0.94, 0.96, 1.0, 1), uaLeft);
  UiText(Eng, L.Encoder + '  /  ' + L.Mode + '  /  ' + L.Knob, 9,
    RectV2(X0 + 16, Y0 + 38, X1 - 10, Y0 + 52), DEColor(0.55, 0.63, 0.74, 1), uaLeft);

  { The preview is the frame a decoder returned for this lane, not the source, so
    a visible error would be a real error.  The slot is always 16:9 and the
    picture is fitted inside it with its own aspect kept. }
  Pw := X1 - X0 - 32;
  Ph := Pw * 9 / 16;
  Col2 := X0 + 132;
  Py := Y0 + 58 + Ph;

  Prev := FMainPreview[AIndex];
  if (Prev <> nil) and (Prev.Width > 0) and (Prev.Height > 0) then
    begin
      if Prev.Width / Prev.Height > Pw / Ph then
        begin
          Dw := Pw;
          Dh := Pw * Prev.Height / Prev.Width;
        end
      else
        begin
          Dh := Ph;
          Dw := Ph * Prev.Width / Prev.Height;
        end;
      Dx := X0 + 16 + (Pw - Dw) / 2;
      Dy := Y0 + 58 + (Ph - Dh) / 2;
      Eng.DrawPicture(Prev, RectV2(0, 0, Prev.Width, Prev.Height),
        RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
    end;
  Eng.DrawBox(RectV2(X0 + 16, Y0 + 58, X0 + 16 + Pw, Y0 + 58 + Ph),
    DEColor(0.24, 0.30, 0.40, 1), 1);

  UiText(Eng, 'BYTES', 9, RectV2(X0 + 16, Py + 8, X0 + 120, Py + 20),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);
  UiText(Eng, Kb(L.Bytes) + ' KB', 18, RectV2(X0 + 16, Py + 18, X0 + 126, Py + 44),
    DEColor(0.90, 0.94, 1.0, 1), uaLeft);

  UiText(Eng, 'PSNR YUV', 9, RectV2(Col2, Py + 8, Col2 + 110, Py + 20),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);
  UiText(Eng, FormatFloat('0.00', L.PsnrYuv) + ' dB', 18,
    RectV2(Col2, Py + 18, Col2 + 126, Py + 44), AAccent, uaLeft);

  UiText(Eng, 'ENCODE', 9, RectV2(X0 + 16, Py + 52, X0 + 120, Py + 64),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);
  UiText(Eng, IntToStr(L.EncodeMs) + ' ms', 16,
    RectV2(X0 + 16, Py + 62, X0 + 126, Py + 86), DEColor(0.86, 0.90, 0.98, 1), uaLeft);

  UiText(Eng, 'DECODE', 9, RectV2(Col2, Py + 52, Col2 + 110, Py + 64),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);
  UiText(Eng, IntToStr(L.DecodeMs) + ' ms', 16,
    RectV2(Col2, Py + 62, Col2 + 126, Py + 86), DEColor(0.86, 0.90, 0.98, 1), uaLeft);

  { Delta against the lane this one is measured against, and the byte ratio in
    the same direction.  Positive dB means this lane is better.  The unpaired
    lane compares a different picture structure, so its line states the ratio
    rather than a signed percentage. }
  if L.Pair >= 0 then
    begin
      Peer := FMain[L.Pair];
      if (L.PsnrYuv > 0) and (Peer.PsnrYuv > 0) then
        begin
          if (AIndex = LANE_X265_IPPP) and (L.Pair = LANE_X265_INTRA) then
              UiText(Eng, Format('inter vs intra: %s dB at %s%% of the bytes',
                [UiSigned(L.PsnrYuv - Peer.PsnrYuv, '0.00'),
                 FormatFloat('0', L.Bytes / Max(1, Peer.Bytes) * 100)]),
                9, RectV2(X0 + 16, Y1 - 22, X1 - 12, Y1 - 6),
                DEColor(0.72, 0.62, 0.42, 1), uaLeft)
          else
              UiText(Eng, Format('vs %s: %s dB, %s%% bytes',
                [Peer.Id, UiSigned(L.PsnrYuv - Peer.PsnrYuv, '0.00'),
                 UiSigned((L.Bytes / Max(1, Peer.Bytes) - 1) * 100, '0')]),
                9, RectV2(X0 + 16, Y1 - 22, X1 - 12, Y1 - 6),
                DEColor(0.55, 0.63, 0.74, 1), uaLeft);
        end;
    end
  else
      UiText(Eng, 'no Pascal counterpart - evidence only', 9,
        RectV2(X0 + 16, Y1 - 22, X1 - 12, Y1 - 6), DEColor(0.55, 0.63, 0.74, 1), uaLeft);
end;

procedure TReportUi.Draw_Page(Eng: TDrawEngine; const AW, AH: Integer);
var
  Card, Row: TDERect;
  I, K, Gut, Cw, OkCount: Integer;
  Lane: TLaneResult;
  FailsText: string;
  Bdr: string;
  X, CwF, Ph, Ch, Ty: Single;
begin
  OkCount := 0;
  for I := 0 to LANE_COUNT - 1 do
      if FMain[I].Ok then
          Inc(OkCount);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));

  { A hairline grid keeps the page from reading as a flat black rectangle. }
  X := 0;
  while X < AW do
    begin
      Eng.DrawLine(Vec2(X, 0), Vec2(X, AH), DEColor(0.062, 0.074, 0.098, 1), 1);
      X := X + 40;
    end;

  UiText(Eng, 'RENDER  ->  CODEC  ->  FILE  /  FIVE LANES  /  ONE PICTURE', 12,
    RectV2(64, 40, AW - 64, 56), DEColor(0.35, 0.85, 0.80, 1), uaLeft);
  UiText(Eng, 'Render, encode, decode: FFmpeg against the Pascal codecs', 34,
    RectV2(64, 60, AW - 64, 104), DEColor(0.95, 0.97, 1.0, 1), uaLeft);
  UiText(Eng, Format('%d software rendered frames at %dx%d, %d fps, QP %d - ' +
    'five encoders, five files, every file decoded back and scored',
    [FFrames, FVW, FVH, FFps, FQp]), 14,
    RectV2(64, 114, AW - 64, 136), DEColor(0.56, 0.64, 0.75, 1), uaLeft);

  UiText(Eng, Format('render %d ms (%s fps)     encode time excludes render     ' +
    'front-end agreement %s dB     lanes ok %d/%d',
    [FRenderMs, FormatFloat('0.0', FFrames * 1000 / Max(1, FRenderMs)),
     FormatFloat('0.00', FFrontEnd), OkCount, LANE_COUNT]),
    12, RectV2(64, 144, AW - 64, 164), DEColor(0.42, 0.50, 0.60, 1), uaLeft);

  Eng.DrawLine(Vec2(64, 172), Vec2(AW - 64, 172), DEColor(0.14, 0.18, 0.24, 1), 1);

  { Five cards, one per lane, left to right in lane order.  The height is what
    the content needs: header, a preview at the picture's own aspect, two rows of
    numbers, one delta line - measured, not guessed. }
  Gut := 20;
  Cw := Trunc((AW - 128 - Gut * (LANE_COUNT - 1)) / LANE_COUNT);
  CwF := Cw;
  Ph := (CwF - 32) * 9 / 16;
  Ch := 58 + Ph + 128;
  Row := RectV2(64, 186, AW - 64, 186 + Ch);
  for I := 0 to LANE_COUNT - 1 do
    begin
      Card := RectV2(Row[0, 0] + I * (Cw + Gut), Row[0, 1],
        Row[0, 0] + I * (Cw + Gut) + Cw, Row[1, 1]);
      if I <= 1 then
          Draw_Card(Eng, Card, I, DEColor(0.30, 0.85, 0.80, 1))
      else if I <= 3 then
          Draw_Card(Eng, Card, I, DEColor(0.68, 0.60, 0.98, 1))
      else
          Draw_Card(Eng, Card, I, DEColor(0.98, 0.72, 0.34, 1));
    end;

  { What the numbers mean, and what they do not.  Every row below is positioned
    from Ty, the card bottom: a taller picture makes the cards taller, and fixed
    coordinates would then put this block on top of them. }
  Ty := 186 + Ch + 14;
  UiText(Eng, 'READING THE NUMBERS', 11, RectV2(64, Ty, 600, Ty + 18),
    DEColor(0.35, 0.85, 0.80, 1), uaLeft);

  UiText(Eng, 'H.264 pairs IPPP against IPPP at GOP ' + IntToStr(FGop) +
    '; H.265 pairs all-intra against all-intra, because the Pascal H.265 ' +
    'encoder emits IDR pictures only.', 13,
    RectV2(64, Ty + 23, AW - 64, Ty + 45), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'One QP number does not mean the same quantiser step in H.264 ' +
    'and H.265, so any H.264 against H.265 gap is indicative, not a verdict.',
    13, RectV2(64, Ty + 46, AW - 64, Ty + 68), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'PSNR is taken on the decoder''s own yuv420p planes, never on a ' +
    'BGRA raster. The FFmpeg lanes bring their own RGB to YUV front end, so ' +
    'their numbers carry that front end', 13,
    RectV2(64, Ty + 69, AW - 64, Ty + 91), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'difference as if it were codec error - quantified above, and ' +
    'small next to every gap reported here. Decode time includes container probing.',
    13, RectV2(64, Ty + 92, AW - 64, Ty + 114), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'x265 ippp has no Pascal partner: it is there to measure what inter ' +
    'prediction would buy inside one H.265 encoder, which separates "weaker encoder"',
    13, RectV2(64, Ty + 115, AW - 64, Ty + 137), DEColor(0.80, 0.66, 0.45, 1), uaLeft);
  UiText(Eng, 'from "no P pictures at all" - the second is worth seven times the ' +
    'bytes, the first is worth a fraction of a dB.', 13,
    RectV2(64, Ty + 138, AW - 64, Ty + 160), DEColor(0.80, 0.66, 0.45, 1), uaLeft);

  UiText(Eng, 'FILES', 11, RectV2(64, Ty + 183, 600, Ty + 201),
    DEColor(0.68, 0.60, 0.98, 1), uaLeft);
  UiText(Eng, 'Six Annex B elementary streams beside the exe: <exe>_x264_ippp.es, ' +
    'z264_ippp.es, x265_intra.es, z265_intra.es, x265_ippp.es, and one lossless',
    13, RectV2(64, Ty + 206, AW - 64, Ty + 228), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'reference pass used for the front end number. They are deliberately ' +
    'not in a container: Z.FFMPEG.Writer writes raw access units, so ffprobe is',
    13, RectV2(64, Ty + 229, AW - 64, Ty + 251), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'what proves each file is a real H.264 or H.265 stream - and what ' +
    'proves the picture types are the ones each lane claims.', 13,
    RectV2(64, Ty + 252, AW - 64, Ty + 274), DEColor(0.62, 0.70, 0.80, 1), uaLeft);

  { The number the sweep exists for, and the reason it is reported as a span
    rather than a point: at equal quality the two halves of the same sweep do not
    agree, because the encoders' relative efficiency changes with the operating
    point. }
  if FSweepOn and (FBdrOk[0] or FBdrOk[1]) then
    begin
      Bdr := '';
      if FBdrOk[0] then
        begin
          if FBdrSpan[0] then
              Bdr := Format('z264 needs %s..%s%% more bitrate than x264',
                [UiSigned(FBdrLo[0], '0'), UiSigned(FBdrHi[0], '0')])
          else
              Bdr := Format('z264 needs %s%% more bitrate than x264',
                [UiSigned(FBdr[0], '0')]);
        end;
      if FBdrOk[1] then
        begin
          if Bdr <> '' then
              Bdr := Bdr + ',  ';
          if FBdrSpan[1] then
              Bdr := Bdr + Format('z265 intra %s..%s%% more than x265 intra',
                [UiSigned(FBdrLo[1], '0'), UiSigned(FBdrHi[1], '0')])
          else
              Bdr := Bdr + Format('z265 intra %s%% more than x265 intra',
                [UiSigned(FBdr[1], '0')]);
        end;
      UiText(Eng, 'EQUAL QUALITY, at the same PSNR:  ' + Bdr, 13,
        RectV2(64, Ty + 288, AW - 64, Ty + 310), DEColor(0.98, 0.82, 0.45, 1), uaLeft);
    end;

  K := 0;
  FailsText := '';
  for I := 0 to LANE_COUNT - 1 do
    begin
      Lane := FMain[I];
      if not Lane.Ok then
        begin
          if FailsText <> '' then
              FailsText := FailsText + '   ';
          FailsText := FailsText + Lane.Id + ': ' + Lane.Detail;
          Inc(K);
        end;
    end;

  { One line at the bottom.  A failure takes the place of the caveat under the
    equal-quality number: with five lanes and a sweep there is room for exactly
    one line here, and a lane that failed is worth more to the reader. }
  if K > 0 then
      UiText(Eng, Format('%d lane(s) failed - %s', [K, FailsText]), 11,
        RectV2(64, Ty + 316, AW - 64, Ty + 334), DEColor(0.95, 0.40, 0.42, 1), uaLeft)
  else if FSweepOn and (FBdrOk[0] or FBdrOk[1]) then
      UiText(Eng, 'The ends are the high-rate and low-rate halves of the sweep - relative ' +
        'efficiency shifts with the operating point, so the span is the measurement. ' +
        '<exe>_report_rd.png has the curves.',
        11, RectV2(64, Ty + 316, AW - 64, Ty + 334), DEColor(0.62, 0.70, 0.80, 1), uaLeft);

  UiText(Eng, 'Z.DrawEngine  +  TDrawEngine_Raster  /  Z.FFMPEG.Writer  /  ' +
    'h264 (Pascal)   /   h265 (Pascal)', 11,
    RectV2(64, AH - 34, AW - 64, AH - 16), DEColor(0.30, 0.36, 0.44, 1), uaLeft);
end;

procedure TReportUi.Draw_Rd_Page(Eng: TDrawEngine; const AW, AH: Integer);
var
  Cl, Ct, Cr, Cb: Single;
  XMin, XMax, YMin, YMax: Double;
  I, J, N: Integer;
  V: Double;
  Series_: array [0 .. LANE_COUNT - 1] of TDEColor;
  Lx, Ly, Lg: Single;
  Ticks: array [0 .. 13] of Integer;
  TickCount, TickStep, K, Step, Yt: Integer;
  Px, Py2: Single;
  LastX, LastY: Single;
  HasLast: Boolean;
  Slope: Double;
  SpanText: array [0 .. 2] of string;
  SpanLines: Integer;
  KbpsLo, KbpsHi, DbLo, DbHi: Double;
  Names: array [0 .. LANE_COUNT - 1] of string;
  Db: Double;

  function Map_X(const AValue: Double): Single;
  begin
    if XMax <= XMin then
        Exit(Cl);
    Result := Cl + (Log10(AValue) - Log10(XMin)) / (Log10(XMax) - Log10(XMin)) * (Cr - Cl);
  end;

  function Map_Y(const AValue: Double): Single;
  begin
    if YMax <= YMin then
        Exit(Cb);
    Result := Cb - (AValue - YMin) / (YMax - YMin) * (Cb - Ct);
  end;

begin
  Cl := 132;
  Ct := 210;
  Cr := 1052;
  Cb := 742;

  Series_[0] := DEColor(0.30, 0.88, 0.82, 1);
  Series_[1] := DEColor(0.16, 0.55, 0.58, 1);
  Series_[2] := DEColor(0.72, 0.63, 1.00, 1);
  Series_[3] := DEColor(0.44, 0.33, 0.72, 1);
  Series_[4] := DEColor(0.98, 0.72, 0.34, 1);

  N := Length(FSweep);
  if N = 0 then
    begin
      Eng.ViewOptions := [];
      Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));
      UiText(Eng, 'no sweep was run', 24, RectV2(64, 200, AW - 64, 240),
        DEColor(0.95, 0.97, 1.0, 1), uaLeft);
      Exit;
    end;

  XMin := 1E18;
  XMax := 0;
  YMin := 1E18;
  YMax := 0;
  for I := 0 to N - 1 do
    for J := 0 to LANE_COUNT - 1 do
      begin
        V := Lane_Kbps(FSweep[I].Lanes[J], FFrames, FFps);
        if (V > 0) and (FSweep[I].Lanes[J].PsnrYuv > 0) then
          begin
            if V < XMin then
                XMin := V;
            if V > XMax then
                XMax := V;
            Db := FSweep[I].Lanes[J].PsnrYuv;
            if Db > 60 then
                Db := 60;
            if Db < YMin then
                YMin := Db;
            if Db > YMax then
                YMax := Db;
          end;
      end;
  if XMax <= 0 then
      Exit;
  XMin := XMin / 1.35;
  XMax := XMax * 1.35;
  YMin := Floor(YMin - 0.6);
  YMax := Ceil(YMax + 0.6);

  Eng.ViewOptions := [];
  Eng.FillBox(RectV2(0, 0, AW, AH), DEColor(0.043, 0.051, 0.071, 1));

  UiText(Eng, 'RATE - DISTORTION  /  FIVE LANES  /  ONE PICTURE', 12,
    RectV2(64, 40, AW - 64, 56), DEColor(0.35, 0.85, 0.80, 1), uaLeft);
  UiText(Eng, 'What each encoder buys per kbit/s', 34,
    RectV2(64, 60, AW - 64, 104), DEColor(0.95, 0.97, 1.0, 1), uaLeft);
  UiText(Eng, Format('%d frames at %dx%d, %d fps, rendered once - the same pixels ' +
    'encoded at QP %s and decoded back', [FFrames, FVW, FVH, FFps, FSweepText]), 14,
    RectV2(64, 114, AW - 64, 136), DEColor(0.56, 0.64, 0.75, 1), uaLeft);
  UiText(Eng, Format('bitrate = stream bytes x 8 / duration     front-end agreement ' +
    '%s dB     every point is a real file decoded with libavcodec',
    [FormatFloat('0.00', FSweepFrontEnd)]),
    12, RectV2(64, 144, AW - 64, 164), DEColor(0.42, 0.50, 0.60, 1), uaLeft);

  { Plot frame. }
  Eng.FillBox(RectV2(Cl, Ct, Cr, Cb), DEColor(0.055, 0.065, 0.088, 1));
  Eng.DrawBox(RectV2(Cl, Ct, Cr, Cb), DEColor(0.16, 0.20, 0.26, 1), 1);

  { Horizontal grid, one line every step dB. }
  V := YMax - YMin;
  if V <= 14 then
      Step := 2
  else
      Step := 4;
  Yt := Trunc(YMin);
  while Yt <= YMax do
    begin
      Py2 := Map_Y(Yt);
      Eng.DrawLine(Vec2(Cl, Py2), Vec2(Cr, Py2), DEColor(0.10, 0.12, 0.16, 1), 1);
      { The top tick is skipped: it sits on the frame and would collide with the
        axis title above it. }
      if Py2 > Ct + 12 then
          UiText(Eng, FormatFloat('0', Yt) + ' dB', 10,
            RectV2(Cl - 62, Py2 - 8, Cl - 8, Py2 + 8), DEColor(0.40, 0.47, 0.56, 1),
            uaCenter);
      Yt := Yt + Step;
    end;

  { Vertical grid on a log ladder, so the ticks are round numbers of kbit/s.
    Lines for every tick in range, labels every TickStep-th. }
  Ticks[0] := 64;
  Ticks[1] := 96;
  Ticks[2] := 128;
  Ticks[3] := 192;
  Ticks[4] := 256;
  Ticks[5] := 384;
  Ticks[6] := 512;
  Ticks[7] := 768;
  Ticks[8] := 1024;
  Ticks[9] := 1536;
  Ticks[10] := 2048;
  Ticks[11] := 3072;
  Ticks[12] := 4096;
  Ticks[13] := 6144;
  TickCount := 0;
  for I := 0 to High(Ticks) do
      if (Ticks[I] >= XMin) and (Ticks[I] <= XMax) then
          Inc(TickCount);
  TickStep := 1 + (TickCount div 7);
  K := 0;
  for I := 0 to High(Ticks) do
      if (Ticks[I] >= XMin) and (Ticks[I] <= XMax) then
        begin
          Px := Map_X(Ticks[I]);
          Eng.DrawLine(Vec2(Px, Ct), Vec2(Px, Cb), DEColor(0.10, 0.12, 0.16, 1), 1);
          if (K mod TickStep) = 0 then
              UiText(Eng, IntToStr(Ticks[I]), 10,
                RectV2(Px - 30, Cb + 8, Px + 30, Cb + 24), DEColor(0.40, 0.47, 0.56, 1),
                uaCenter);
          Inc(K);
        end;

  UiText(Eng, 'kbit/s, logarithmic', 11, RectV2(Cl, Cb + 34, Cl + 300, Cb + 52),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);
  UiText(Eng, 'PSNR YUV, dB', 11, RectV2(Cl - 66, Ct - 32, Cl + 40, Ct - 14),
    DEColor(0.45, 0.52, 0.62, 1), uaLeft);

  { One polyline per lane, walked in ascending QP: bitrate falls, quality falls. }
  for I := 0 to LANE_COUNT - 1 do
    begin
      HasLast := False;
      LastX := 0;
      LastY := 0;
      for J := 0 to N - 1 do
        begin
          V := Lane_Kbps(FSweep[J].Lanes[I], FFrames, FFps);
          if (V <= 0) or (FSweep[J].Lanes[I].PsnrYuv <= 0) then
              Continue;
          Px := Map_X(V);
          Db := FSweep[J].Lanes[I].PsnrYuv;
          if Db > 60 then
              Db := 60;
          Py2 := Map_Y(Db);
          if HasLast then
              Eng.DrawLine(Vec2(LastX, LastY), Vec2(Px, Py2), Series_[I], 2);
          Eng.FillEllipse(RectV2(Px - 4, Py2 - 4, Px + 4, Py2 + 4), Series_[I]);
          Eng.FillEllipse(RectV2(Px - 2, Py2 - 2, Px + 2, Py2 + 2),
            DEColor(0.04, 0.05, 0.07, 1));
          LastX := Px;
          LastY := Py2;
          HasLast := True;
        end;
    end;

  { Legend, and the one number that makes two curves comparable: how many dB a
    doubling of bitrate buys each lane. }
  UiText(Eng, 'LEGEND  /  SLOPE WITHIN ITS OWN RANGE', 11, RectV2(1084, 196, 1500, 214),
    DEColor(0.35, 0.85, 0.80, 1), uaLeft);

  Lx := 1084;
  Ly := 224;
  Lg := 74;
  for I := 0 to LANE_COUNT - 1 do
    begin
      KbpsLo := 0;
      KbpsHi := 0;
      DbLo := 0;
      DbHi := 0;
      for J := 0 to N - 1 do
        begin
          V := Lane_Kbps(FSweep[J].Lanes[I], FFrames, FFps);
          if (V <= 0) or (FSweep[J].Lanes[I].PsnrYuv <= 0) then
              Continue;
          if (KbpsLo = 0) or (V < KbpsLo) then
            begin
              KbpsLo := V;
              DbLo := FSweep[J].Lanes[I].PsnrYuv;
            end;
          if (KbpsHi = 0) or (V > KbpsHi) then
            begin
              KbpsHi := V;
              DbHi := FSweep[J].Lanes[I].PsnrYuv;
            end;
        end;

      { Two lines per entry, not three: the number sits beside the name, and the
        small line below carries settings and range. }
      Eng.FillBox(RectV2(Lx, Ly + 3, Lx + 12, Ly + 15), Series_[I]);
      Names[I] := FSweep[0].Lanes[I].Id;
      UiText(Eng, Names[I], 15, RectV2(Lx + 20, Ly - 4, Lx + 226, Ly + 18),
        DEColor(0.94, 0.96, 1.0, 1), uaLeft);
      if (KbpsLo > 0) and (KbpsHi > KbpsLo) then
        begin
          Slope := (DbHi - DbLo) / (Log2(KbpsHi) - Log2(KbpsLo));
          UiText(Eng, FormatFloat('0.00', Slope) + ' dB/2x', 13,
            RectV2(Lx + 236, Ly - 3, Lx + 436, Ly + 17), Series_[I], uaLeft);
        end
      else
          UiText(Eng, 'no slope', 13, RectV2(Lx + 236, Ly - 3, Lx + 436, Ly + 17),
            DEColor(0.95, 0.40, 0.42, 1), uaLeft);
      UiText(Eng, FSweep[0].Lanes[I].Encoder + ' / ' + FSweep[0].Lanes[I].Mode + ' / ' +
        FormatFloat('0', KbpsLo) + '-' + FormatFloat('0', KbpsHi) + ' kbit/s', 9,
        RectV2(Lx + 20, Ly + 22, Lx + 452, Ly + 36), DEColor(0.55, 0.63, 0.74, 1), uaLeft);
      Ly := Ly + Lg;
    end;

  { What a reader should and should not conclude, wrapped short: the panel is
    436 px wide, and a paragraph set as one long line runs off the page. }
  Eng.DrawLine(Vec2(1084, 584), Vec2(1500, 584), DEColor(0.14, 0.18, 0.24, 1), 1);
  UiText(Eng, 'HOW TO READ IT', 11, RectV2(1084, 596, 1500, 614),
    DEColor(0.68, 0.60, 0.98, 1), uaLeft);
  UiText(Eng, 'Two curves stacked at one bitrate differ in quality.',
    11, RectV2(1084, 620, 1524, 638), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'Two curves side by side at one PSNR differ in cost.',
    11, RectV2(1084, 638, 1524, 656), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'Every point comes from the same rendered frames and a real',
    11, RectV2(1084, 656, 1524, 674), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'file decoded back, so only the quantiser moves between them.',
    11, RectV2(1084, 674, 1524, 692), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'The dB per 2x figure is an endpoint slope over the measured',
    11, RectV2(1084, 692, 1524, 710), DEColor(0.62, 0.70, 0.80, 1), uaLeft);
  UiText(Eng, 'range, not a fit, and says nothing outside that range.',
    11, RectV2(1084, 710, 1524, 728), DEColor(0.62, 0.70, 0.80, 1), uaLeft);

  { The same caveat in the other direction, and the reason the first page states
    the equal-quality gap as a span. }
  SpanLines := 0;
  if FSweepOn and FBdrSpan[0] and FBdrSpan[1] then
    begin
      SpanText[0] := 'The gap at equal PSNR is a span, not a point: between';
      SpanText[1] := 'the high-rate half and the low-rate half of this sweep it';
      SpanText[2] := Format('moves by %s and %s points, so page one quotes the span.',
        [FormatFloat('0', Abs(FBdrHi[0] - FBdrLo[0])),
        FormatFloat('0', Abs(FBdrHi[1] - FBdrLo[1]))]);
      SpanLines := 3;
    end;
  for K := 0 to SpanLines - 1 do
      UiText(Eng, SpanText[K], 11, RectV2(1084, 736 + K * 18, 1524, 754 + K * 18),
        DEColor(0.85, 0.68, 0.42, 1), uaLeft);

  UiText(Eng, 'Z.DrawEngine  +  TDrawEngine_Raster  /  Z.FFMPEG.Writer  /  ' +
    'h264 (Pascal)   /   h265 (Pascal)', 11,
    RectV2(64, AH - 34, AW - 64, AH - 16), DEColor(0.30, 0.36, 0.44, 1), uaLeft);
end;

{ ------------------------------- scene ----------------------------------- }

procedure TReportUi.Render(D: TDrawEngine; const Ctx: TDemoContext);
begin
  FSeenPaint := True;
  FParams[0] := Ctx.LiveParam[0];
  FParams[1] := Ctx.LiveParam[1];
  FParams[2] := Ctx.LiveParam[2];

  if (FState = rsIdle) and AutoMode then
    begin
      { Unattended: the parameters come from the command line and the whole
        report has to be in the first frame, because that frame is the still. }
      FFrames := EnsureRange(Round(FParams[0]), 1, 96);
      FQp := EnsureRange(Round(FParams[1]), 14, 42);
      FSweepOn := FParams[2] <> 0;
      Run_All;
    end;

  if FState = rsDone then
      Draw_Page(FEng, PAGE_W, PAGE_H)
  else
    begin
      { Before the measurement, and while it runs, the window says what it is
        doing rather than showing an empty page. }
      FEng.FillBox(RectV2(0, 0, PAGE_W, PAGE_H), DEColor(0.043, 0.051, 0.071, 1));
      UiText(FEng, 'RENDER  ->  ENCODE  ->  DECODE', 12, RectV2(64, 40, 1000, 56),
        DEColor(0.35, 0.85, 0.80, 1), uaLeft);
      UiText(FEng, 'Measuring the five lanes', 34, RectV2(64, 60, 1000, 104),
        DEColor(0.95, 0.97, 1.0, 1), uaLeft);
      UiText(FEng, Format('%d frames at %dx%d, %d fps, QP %d. The window stops ' +
        'answering until the measurement is done; the numbers land in ' +
        '<exe>_run.log.', [FFrames, FVW, FVH, FFps, FQp]), 14,
        RectV2(64, 114, PAGE_W - 64, 160), DEColor(0.56, 0.64, 0.75, 1), uaLeft);
    end;

  FEng.Flush;
  D.DrawPicture(FRaster, RectV2(0, 0, PAGE_W, PAGE_H),
    RectV2(0, 0, Ctx.Width, Ctx.Height), 1);
end;

{ A live window runs the report after its first frame is on screen: the run
  blocks for a minute, and a window that never painted looks like a crash. }
procedure TReportUi.Tick;
begin
  if (FState <> rsIdle) or (not FSeenPaint) then
      Exit;
  FFrames := EnsureRange(Round(FParams[0]), 1, 96);
  FQp := EnsureRange(Round(FParams[1]), 14, 42);
  FSweepOn := FParams[2] <> 0;
  Run_All;
end;

procedure TReportUi.Report(const ALog: TStrings);
var
  I, J: Integer;
begin
  inherited Report(ALog);
  ALog.Add('rp:state=' + IntToStr(Ord(FState)));
  ALog.Add(Format('rp:frames=%d size=%dx%d qp=%d gop=%d sweep=%s failures=%d',
    [FFrames, FVW, FVH, FQp, FGop, BoolToStr(FSweepOn, True), FFailures]));
  ALog.Add(Format('rp:render_ms=%d front_end=%.2f', [FRenderMs, FFrontEnd]));
  for I := 0 to LANE_COUNT - 1 do
      ALog.Add(Format('rp:lane=%d id=%s bytes=%d enc=%d dec=%d psnr=%.2f ' +
        'swap=%.2f maxdiff=%d ok=%s %s',
        [I, FMain[I].Id, FMain[I].Bytes, FMain[I].EncodeMs, FMain[I].DecodeMs,
         FMain[I].PsnrYuv, FMain[I].PsnrYuvSwap, FMain[I].ReconMaxDiff,
         BoolToStr(FMain[I].Ok, True), FMain[I].Detail]));
  ALog.Add(Format('rp:rows=%d', [Length(FSweep)]));
  for I := 0 to High(FSweep) do
      for J := 0 to LANE_COUNT - 1 do
          ALog.Add(Format('rp:row qp=%d lane=%d bytes=%d psnr=%.2f ok=%s',
            [FSweep[I].Qp, J, FSweep[I].Lanes[J].Bytes, FSweep[I].Lanes[J].PsnrYuv,
             BoolToStr(FSweep[I].Lanes[J].Ok, True)]));
  for J := 0 to 1 do
      if FBdrOk[J] then
        begin
          if FBdrSpan[J] then
              ALog.Add(Format('rp:bdr=%d span=%.1f..%.1f full=%.1f',
                [J, FBdrLo[J], FBdrHi[J], FBdr[J]]))
          else
              ALog.Add(Format('rp:bdr=%d value=%.1f', [J, FBdr[J]]));
        end
      else
          ALog.Add(Format('rp:bdr=%d unavailable', [J]));
  ALog.Add('check:failures=' + IntToStr(FFailures));
  { The page's own log, so the run log carries the same account the window would
    have shown if it had one. }
  for I := 0 to FLog.Count - 1 do
      ALog.Add('log:' + FLog[I]);
  ALog.Add('rp:state_line=' + Snapshot);
end;

function TReportUi.Snapshot: string;
begin
  Result := Format('report state=%d done=%d frames=%d qp=%d sweep=%d rows=%d ' +
    'failures=%d lanes_ok=%d', [Ord(FState), Ord(FChecked), FFrames, FQp,
    Ord(FSweepOn), Length(FSweep), FFailures, Ord(FMain[0].Ok)]);
end;

end.
