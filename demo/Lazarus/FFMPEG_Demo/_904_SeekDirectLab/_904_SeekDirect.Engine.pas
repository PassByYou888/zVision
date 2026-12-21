unit _904_SeekDirect.Engine;

{
  THE RANDOM ACCESS LAB  (engine, platform free)
  =============================================

  Port of S:\FFMPEG_Demo\_904_SeekIndexFMX\_904_SeekIndexFMX.Engine.pas.

  WHAT IT MEASURES
  ----------------
  A player that can only play forward is a viewer.  Everything a player, an
  editor or a thumbnail strip needs sits on one property: seeking to time T must
  produce the same picture as playing up to T.  That property is easy to claim
  and easy to get wrong, because a seek lands on the previous keyframe and the
  decoder then has to drop the frames in between - drop one too many and every
  seek is a frame off, drop one too few and the picture belongs to the wrong
  time.

  So this unit does not seek and show, it measures:

    1. Scan     decode the whole file once, in order, and record for every frame
                its time, whether it is a keyframe, its picture type and the sum
                of its luma samples.  That table is the truth.  The same pass
                keeps one small raster per frame, which is what the contact sheet
                and the preview are made of.
    2. Certify  seek to every (or every Nth) frame by its own timestamp, decode
                one picture and compare its luma sum with the table.

  Luma is summed from the decoder's own planes, before the sws_scale that fills
  a raster, exactly as the cross-platform probe does: an extra colour conversion
  would put the same rounding error on both sides of the comparison and hide a
  one-frame slip behind a tolerance.  ResetFit only changes the raster the reader
  writes, never the planes, so scanning with thumbnails on and then comparing
  full size luma is consistent.

  SLICED, NOT BLOCKING (kept from the original)
  ---------------------------------------------
  Both passes exist twice: as Begin / Slice pairs the page advances from its
  timer, and as the blocking Scan / Certify / Run_All the unattended run uses.
  A sliced pass keeps the window repainting while the measurement runs, with no
  lock around any table, because only the GUI thread ever touches one.

  PORT NOTE: TStopwatch does not exist in FPC 3.2.2.  Pb_Us_Now below is a
  monotonic microsecond clock; a millisecond clock would fold the 1.6 - 31 ms
  seeks measured on this machine into three bins, which is the whole point of
  the measurement.
}

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, Math,
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  Z.Core, Z.PascalStrings, Z.MemoryRaster, Z.FFMPEG, Z.FFMPEG.Reader;

const
  { A lab run never needs more than this; a longer file is scanned up to the cap
    and the cap is reported instead of quietly truncating the table. }
  PB_MAX_FRAMES = 20000;
  { Above this many frames the per frame thumbnails are not kept: at 192 x 108
    BGRA that is 83 KB each, and 1200 of them already exceed the point where a
    thumbnail strip is useful. }
  PB_THUMB_FRAME_LIMIT = 1200;

type
  TPB_Frame_Rec = record
    Index: Integer;
    Time: Double;          // presentation time of this frame, seconds
    Luma: Int64;           // sum of the decoder's luma plane
    Key: Boolean;          // AV_FRAME_FLAG_KEY
    Pic: Integer;          // AV_PICTURE_TYPE_*, 0 when the decoder does not say
  end;

  TPB_Seek_Rec = record
    Target: Integer;
    Want: Int64;
    Got: Int64;
    Got_Time: Double;
    Match: Boolean;
    Ms: Double;
  end;

  TPB_Stage = (pbIdle, pbScanning, pbCertifying, pbDone, pbFailed);

{ Monotonic microseconds.  The single clock both passes are timed with, exported
  so a page can stamp a note without inventing a second notion of time. }
function Pb_Us_Now: Int64;

type
  { One object owns one reader and every table a page needs.  It never touches a
    form or a timer, so the page and the unattended run drive the same code. }
  TPB_Lab = class
  private
    FRd: TFFMPEG_Reader;
    FSource: string;
    FFrames: array of TPB_Frame_Rec;
    FSeeks: array of TPB_Seek_Rec;
    FThumb: array of TMRaster;
    FThumbs: Boolean;
    FStage: TPB_Stage;
    FLog: TStringList;
    FErr: string;
    FFrame_Count: Integer;
    FDeclared: Int64;
    FW, FH: Integer;
    FFps: Double;
    FDuration: Double;
    FCodec: string;
    FCertified: Integer;
    FMatched: Integer;
    FMax_Delta: Int64;
    FAvg_Ms: Double;
    FMin_Ms, FMax_Ms: Double;

    { slicing state }
    FTile_W, FTile_H: Integer;
    FScan_N: Integer;
    FScan_Us: Int64;
    FScan_Ms: Integer;
    FCert_I: Integer;
    FCert_Step: Integer;
    FCert_Tested: Integer;
    FCert_Sum_Ms: Double;
    FProgress_Done: Integer;
    FProgress_Total: Integer;

    function Sum_Luma(f: PAVFrame): Int64;
    function Read_One(out Luma: Int64; out Got_Time: Double): Boolean;
    procedure Note(const S: string);
    procedure Drop_Thumbs;
    procedure Finish_Scan;
    procedure Finish_Certify;
  public
    constructor Create(const ASource: string);
    destructor Destroy; override;

    { Opens the container and fills in the stream facts.  Returns False and sets
      Error_Text when the source cannot be opened at all. }
    function Open: Boolean;

    { Pass 1, sequential only, in one call. }
    function Scan(ATile_W, ATile_H: Integer): Boolean;
    { Pass 2, in one call.  AStep = 1 certifies every frame. }
    function Certify(AStep: Integer): Boolean;
    procedure Run_All(AStep, ATile_W, ATile_H: Integer);

    { The same two passes, advanced a few frames at a time.  Slice returns True
      when the pass has ended, either finished or stopped early. }
    function Scan_Begin(ATile_W, ATile_H: Integer): Boolean;
    function Scan_Slice(ACount: Integer): Boolean;
    function Certify_Begin(AStep: Integer): Boolean;
    function Certify_Slice(ACount: Integer): Boolean;
    { Closes a sliced run: pbDone when every seek matched, pbFailed otherwise.
      The blocking Run_All does the same thing inline, so both paths agree. }
    procedure Sealed;
    { Releases the reader without destroying the tables, so a page can re-open
      the same clip (R) or another one (O) and hand the old lab to the bin. }
    procedure Close;

    property Source: string read FSource;
    property Stage: TPB_Stage read FStage;
    property Error_Text: string read FErr;
    property Log_Lines: TStringList read FLog;
    property Frame_Count: Integer read FFrame_Count;
    property Declared_Frames: Int64 read FDeclared;
    property Frame_W: Integer read FW;
    property Frame_H: Integer read FH;
    property FPS: Double read FFps;
    property Duration: Double read FDuration;
    property Codec_Name: string read FCodec;
    property Certified: Integer read FCertified;
    property Matched: Integer read FMatched;
    property Max_Delta: Int64 read FMax_Delta;
    property Avg_Ms: Double read FAvg_Ms;
    property Min_Ms: Double read FMin_Ms;
    property Max_Ms: Double read FMax_Ms;
    property Thumbs_Kept: Boolean read FThumbs;
    property Scan_Ms: Integer read FScan_Ms;
    { What a progress bar may honestly show: frames scanned, then seeks tested. }
    property Progress_Done: Integer read FProgress_Done;
    property Progress_Total: Integer read FProgress_Total;

    function Key_Count: Integer;
    function Key_Frame(AIndex: Integer): Integer;
    function Thumb(AFrame: Integer): TMRaster;
    function Frame_Rec(AIndex: Integer): TPB_Frame_Rec;
    function Seek_Rec(AIndex: Integer): TPB_Seek_Rec;
    function Seek_Index_Of(AFrame: Integer): Integer;
    function GOP_Min: Integer;
    function GOP_Max: Integer;
    function GOP_Avg: Double;
    { The text the page and the log both use, so a number on screen and a number
      in the run log cannot disagree. }
    function Summary_Line: string;
    function Source_Line: string;
  end;

implementation

const
  PB_LOG_MAX = 400;

{$IFDEF MSWINDOWS}
var
  G_QPC_Freq: Int64 = 0;
{$ENDIF}

function Pb_Us_Now: Int64;
{$IFDEF MSWINDOWS}
var
  c: Int64;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  { The frequency is fetched once and cached: this is called twice per seek and
    once per scan slice, and the value never changes while the process lives. }
  if G_QPC_Freq = 0 then
    begin
      if not QueryPerformanceFrequency(G_QPC_Freq) then
          G_QPC_Freq := 0;
      if G_QPC_Freq <= 0 then
          G_QPC_Freq := 1;
    end;
  if QueryPerformanceCounter(c) then
      Result := (c div G_QPC_Freq) * 1000000 + (c mod G_QPC_Freq) * 1000000 div G_QPC_Freq
  else
      Result := Int64(GetTickCount64) * 1000;
  {$ELSE}
  Result := Int64(GetTickCount64) * 1000;
  {$ENDIF}
end;

constructor TPB_Lab.Create(const ASource: string);
begin
  inherited Create;
  FSource := ASource;
  FLog := TStringList.Create;
  FStage := pbIdle;
end;

destructor TPB_Lab.Destroy;
begin
  Drop_Thumbs;
  if FRd <> nil then
      FreeAndNil(FRd);
  FreeAndNil(FLog);
  inherited Destroy;
end;

procedure TPB_Lab.Close;
begin
  if FRd <> nil then
      FreeAndNil(FRd);
end;

procedure TPB_Lab.Drop_Thumbs;
var
  i: Integer;
begin
  for i := 0 to High(FThumb) do
    if FThumb[i] <> nil then
        FThumb[i].Free;
  SetLength(FThumb, 0);
end;

procedure TPB_Lab.Note(const S: string);
begin
  if FLog.Count >= PB_LOG_MAX then
      FLog.Delete(0);
  FLog.Add(S);
end;

function TPB_Lab.Sum_Luma(f: PAVFrame): Int64;
var
  y, x, stride: Integer;
  p: PByte;
  s: Int64;
begin
  Result := 0;
  if (f = nil) or (f^.data[0] = nil) or (f^.width <= 0) or (f^.height <= 0) then
      exit;
  s := 0;
  stride := f^.linesize[0];
  for y := 0 to f^.height - 1 do
    begin
      p := PByte(PAnsiChar(f^.data[0]) + y * stride);
      for x := 0 to f^.width - 1 do
          Inc(s, p[x]);
    end;
  Result := s;
end;

function TPB_Lab.Open: Boolean;
var
  Ps: TPascalString;
begin
  Result := False;
  FStage := pbIdle;
  if not FileExists(FSource) then
    begin
      FErr := 'source not found: ' + FSource;
      FStage := pbFailed;
      Note('pb:error ' + FErr);
      exit;
    end;
  try
      { The reader wants a TPascalString; FPC will not convert an AnsiString to
        it implicitly at the call site, so the conversion is spelled out. }
      Ps := FSource;
      FRd := TFFMPEG_Reader.Create(Ps, False);
  except
      on e: Exception do
        begin
          FErr := e.Message;
          FStage := pbFailed;
          Note('pb:error open ' + FErr);
          exit;
        end;
  end;
  FW := FRd.Width;
  FH := FRd.Height;
  FFps := FRd.PSF;
  FDuration := FRd.Total;
  FDeclared := FRd.CurrentStream_Total_Frame;
  if FRd.VideoCodec <> nil then
      FCodec := string(FRd.VideoCodec^.name)
  else
      FCodec := 'unknown';
  if (FW <= 0) or (FH <= 0) then
    begin
      FErr := 'decoder reports no frame size';
      FStage := pbFailed;
      Note('pb:error ' + FErr);
      exit;
    end;
  Note(Source_Line);
  Result := True;
end;

function TPB_Lab.Source_Line: string;
begin
  Result := Format('pb:src file=%s w=%d h=%d fps=%.3f frames=%d dur=%.3f codec=%s',
    [ExtractFileName(FSource), FW, FH, FPS, FDeclared, FDuration, FCodec]);
end;

function TPB_Lab.Read_One(out Luma: Int64; out Got_Time: Double): Boolean;
begin
  Result := False;
  Luma := 0;
  Got_Time := 0;
  if FRd = nil then
      exit;
  if not FRd.ReadFrame(nil, False) then
      exit;
  Luma := Sum_Luma(FRd.Decoded_Frame);
  Got_Time := FRd.Current;
  Result := True;
end;

{ --------------------------------------------------------------- pass 1 }

function TPB_Lab.Scan_Begin(ATile_W, ATile_H: Integer): Boolean;
begin
  Result := False;
  if FRd = nil then
    begin
      FErr := 'reader is not open';
      FStage := pbFailed;
      exit;
    end;
  FStage := pbScanning;
  SetLength(FFrames, 0);
  Drop_Thumbs;
  if ATile_W < 8 then
      ATile_W := 8;
  if ATile_H < 8 then
      ATile_H := 8;
  FTile_W := ATile_W;
  FTile_H := ATile_H;
  FThumbs := True;
  if FDeclared > PB_THUMB_FRAME_LIMIT then
    begin
      FThumbs := False;
      Note(Format('pb:thumbs off declared=%d limit=%d', [FDeclared, PB_THUMB_FRAME_LIMIT]));
    end;
  { ResetFit decides the size of the raster the reader writes.  It never touches
    the decoded planes, so this one call covers the whole pass and the luma the
    certify pass compares stays full size. }
  FRd.ResetFit(ATile_W, ATile_H);
  FScan_N := 0;
  FScan_Ms := 0;
  FProgress_Done := 0;
  FProgress_Total := FDeclared;
  FScan_Us := Pb_Us_Now;
  Result := True;
end;

function TPB_Lab.Scan_Slice(ACount: Integer): Boolean;
var
  i: Integer;
  r: TMRaster;
  f: PAVFrame;
  luma: Int64;
  t: Double;
  Done: Boolean;
begin
  Result := False;
  if FStage <> pbScanning then
    begin
      Result := True;
      exit;
    end;
  Done := False;
  for i := 1 to Max(1, ACount) do
    begin
      if FScan_N >= PB_MAX_FRAMES then
        begin
          Done := True;
          Break;
        end;
      r := nil;
      if FThumbs then
        begin
          r := TMRaster.Create;
          r.SetSize(FTile_W, FTile_H);
        end;
      { True asks the reader for a copy.  False makes the raster a view onto the
        decoder's one RGB buffer at the full frame stride: every "thumbnail" then
        aliases the same memory, is overwritten by the next frame, and dangles
        once the reader is freed.  The copy is what makes a stored thumbnail mean
        the frame it was taken from. }
      if not FRd.ReadFrame(r, True) then
        begin
          if r <> nil then
              r.Free;
          Done := True;
          Break;
        end;
      f := FRd.Decoded_Frame;
      if f = nil then
        begin
          if r <> nil then
              r.Free;
          Done := True;
          Break;
        end;
      luma := Sum_Luma(f);
      t := FRd.Current;
      if Length(FFrames) <= FScan_N then
          SetLength(FFrames, FScan_N + 64);
      FFrames[FScan_N].Index := FScan_N;
      FFrames[FScan_N].Time := t;
      FFrames[FScan_N].Luma := luma;
      FFrames[FScan_N].Key := (f^.flags and AV_FRAME_FLAG_KEY) <> 0;
      FFrames[FScan_N].Pic := Ord(f^.pict_type);
      if r <> nil then
        begin
          if Length(FThumb) <= FScan_N then
              SetLength(FThumb, FScan_N + 64);
          FThumb[FScan_N] := r;
        end;
      Inc(FScan_N);
      FProgress_Done := FScan_N;
    end;
  if Done then
    begin
      Finish_Scan;
      Result := True;
    end;
end;

procedure TPB_Lab.Finish_Scan;
var
  n: Integer;
begin
  FScan_Ms := (Pb_Us_Now - FScan_Us) div 1000;
  n := FScan_N;
  SetLength(FFrames, n);
  SetLength(FThumb, n);
  if FThumbs and (n > PB_THUMB_FRAME_LIMIT) then
    begin
      { The declaration was wrong or absent and the file is longer than the
        limit: drop what was collected rather than hold a gigabyte of rasters. }
      Drop_Thumbs;
      FThumbs := False;
      Note(Format('pb:thumbs off scanned=%d limit=%d', [n, PB_THUMB_FRAME_LIMIT]));
    end;
  FFrame_Count := n;
  if n = 0 then
    begin
      FErr := 'no picture decoded';
      FStage := pbFailed;
      Note('pb:error ' + FErr);
      exit;
    end;
  if (FDeclared > 0) and (FDeclared <> n) then
      Note(Format('pb:warn declared=%d scanned=%d', [FDeclared, n]));
  Note(Format('pb:scan frames=%d keys=%d gop_min=%d gop_max=%d gop_avg=%.1f scan_ms=%d',
    [n, Key_Count, GOP_Min, GOP_Max, GOP_Avg, FScan_Ms]));
end;

function TPB_Lab.Scan(ATile_W, ATile_H: Integer): Boolean;
begin
  Result := False;
  if not Scan_Begin(ATile_W, ATile_H) then
      exit;
  while not Scan_Slice(256) do
      ;
  Result := FStage <> pbFailed;
end;

{ --------------------------------------------------------------- pass 2 }

function TPB_Lab.Certify_Begin(AStep: Integer): Boolean;
begin
  Result := False;
  if FFrame_Count = 0 then
    begin
      FErr := 'nothing to certify';
      FStage := pbFailed;
      exit;
    end;
  FStage := pbCertifying;
  if AStep < 1 then
      AStep := 1;
  FCert_Step := AStep;
  SetLength(FSeeks, 0);
  FCert_I := 0;
  FCert_Tested := 0;
  FCert_Sum_Ms := 0;
  FMatched := 0;
  FMax_Delta := 0;
  FMin_Ms := 1e9;
  FMax_Ms := 0;
  FCertified := 0;
  FProgress_Done := 0;
  if AStep <= 1 then
      FProgress_Total := FFrame_Count
  else
      FProgress_Total := (FFrame_Count + AStep - 1) div AStep;
  Result := True;
end;

function TPB_Lab.Certify_Slice(ACount: Integer): Boolean;
var
  k: Integer;
  want, got: Int64;
  gt, t0: Double;
  us0: Int64;
  rec: TPB_Seek_Rec;
begin
  Result := False;
  if FStage <> pbCertifying then
    begin
      Result := True;
      exit;
    end;
  for k := 1 to Max(1, ACount) do
    begin
      if FCert_I >= FFrame_Count then
        begin
          Finish_Certify;
          Result := True;
          exit;
        end;
      { The request is the frame's own timestamp from the sequential scan, not
        index / fps: a variable frame rate file would make those two disagree and
        the test would then measure the assumption. }
      t0 := FFrames[FCert_I].Time;
      want := FFrames[FCert_I].Luma;

      us0 := Pb_Us_Now;
      FRd.Seek(t0);
      { No raster is requested here: the comparison is made on the decoder's own
        planes, and asking for one would only pay for a colour conversion the
        test does not read. }
      if not Read_One(got, gt) then
        begin
          { A failed read after a seek is a result, not a reason to stop. }
          got := -1;
          gt := -1;
        end;

      rec.Target := FCert_I;
      rec.Want := want;
      rec.Got := got;
      rec.Got_Time := gt;
      rec.Match := (got = want);
      rec.Ms := (Pb_Us_Now - us0) / 1000;
      if Length(FSeeks) <= FCert_Tested then
          SetLength(FSeeks, FCert_Tested + 64);
      FSeeks[FCert_Tested] := rec;
      Inc(FCert_Tested);

      if rec.Match then
          Inc(FMatched)
      else
        begin
          if got >= 0 then
            begin
              if Abs(got - want) > FMax_Delta then
                  FMax_Delta := Abs(got - want);
            end
          else
              FMax_Delta := -1;
          { Only the first few misses are printed; a systematic offset would
            otherwise fill the log with the same line. }
          if FCert_Tested - FMatched <= 6 then
              Note(Format('pb:seek target=%d want=%d got=%d at=%.3f ms=%.1f match=false',
                [FCert_I, want, got, gt, rec.Ms]));
        end;
      FCert_Sum_Ms := FCert_Sum_Ms + rec.Ms;
      if rec.Ms < FMin_Ms then
          FMin_Ms := rec.Ms;
      if rec.Ms > FMax_Ms then
          FMax_Ms := rec.Ms;
      Inc(FCert_I, FCert_Step);
      FProgress_Done := FCert_Tested;
    end;
end;

procedure TPB_Lab.Finish_Certify;
begin
  SetLength(FSeeks, FCert_Tested);
  FCertified := FCert_Tested;
  if FCert_Tested > 0 then
      FAvg_Ms := FCert_Sum_Ms / FCert_Tested
  else
      FAvg_Ms := 0;
  if FMin_Ms > 1e8 then
      FMin_Ms := 0;
  Note(Summary_Line);
  if not ((FCert_Tested > 0) and (FMatched = FCertified)) then
      FStage := pbFailed;
end;

function TPB_Lab.Certify(AStep: Integer): Boolean;
begin
  Result := False;
  if not Certify_Begin(AStep) then
      exit;
  while not Certify_Slice(256) do
      ;
  Result := (FCertified > 0) and (FMatched = FCertified);
end;

procedure TPB_Lab.Run_All(AStep, ATile_W, ATile_H: Integer);
begin
  FStage := pbIdle;
  if not Open then
      exit;
  if not Scan(ATile_W, ATile_H) then
      exit;
  if not Certify(AStep) then
    begin
      Sealed;
      exit;
    end;
  Sealed;
end;

procedure TPB_Lab.Sealed;
begin
  if (FCertified > 0) and (FMatched = FCertified) then
    begin
      FStage := pbDone;
      Note('pb:state=ok');
    end
  else
      FStage := pbFailed;
end;

function TPB_Lab.Key_Count: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FFrames) do
    if FFrames[i].Key then
        Inc(Result);
end;

function TPB_Lab.Key_Frame(AIndex: Integer): Integer;
var
  i, k: Integer;
begin
  Result := -1;
  k := 0;
  for i := 0 to High(FFrames) do
    if FFrames[i].Key then
      begin
        if k = AIndex then
            exit(i);
        Inc(k);
      end;
end;

function TPB_Lab.Thumb(AFrame: Integer): TMRaster;
begin
  { One raster per frame, indexed by frame number: the contact sheet asks by key
    frame and the preview asks by selection, and both must get the same object. }
  if (AFrame >= 0) and (AFrame < Length(FThumb)) then
      Result := FThumb[AFrame]
  else
      Result := nil;
end;

function TPB_Lab.Frame_Rec(AIndex: Integer): TPB_Frame_Rec;
begin
  if (AIndex >= 0) and (AIndex < Length(FFrames)) then
      Result := FFrames[AIndex]
  else
    begin
      Result.Index := -1;
      Result.Time := 0;
      Result.Luma := 0;
      Result.Key := False;
      Result.Pic := 0;
    end;
end;

function TPB_Lab.Seek_Rec(AIndex: Integer): TPB_Seek_Rec;
begin
  if (AIndex >= 0) and (AIndex < Length(FSeeks)) then
      Result := FSeeks[AIndex]
  else
    begin
      Result.Target := -1;
      Result.Want := 0;
      Result.Got := 0;
      Result.Got_Time := 0;
      Result.Match := False;
      Result.Ms := 0;
    end;
end;

function TPB_Lab.Seek_Index_Of(AFrame: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(FSeeks) do
    if FSeeks[i].Target = AFrame then
        exit(i);
  Result := -1;
end;

function TPB_Lab.GOP_Min: Integer;
var
  i, prev, span: Integer;
  first: Boolean;
begin
  Result := 0;
  prev := -1;
  first := True;
  for i := 0 to High(FFrames) do
    if FFrames[i].Key then
      begin
        if prev >= 0 then
          begin
            span := i - prev;
            if first or (span < Result) then
                Result := span;
            first := False;
          end;
        prev := i;
      end;
end;

function TPB_Lab.GOP_Max: Integer;
var
  i, prev, span: Integer;
begin
  Result := 0;
  prev := -1;
  for i := 0 to High(FFrames) do
    if FFrames[i].Key then
      begin
        if prev >= 0 then
          begin
            span := i - prev;
            if span > Result then
                Result := span;
          end;
        prev := i;
      end;
end;

function TPB_Lab.GOP_Avg: Double;
var
  n, first, last: Integer;
  i: Integer;
begin
  { Measured between the first and the last keyframe, not from the frame count:
    the tail of the file is not a complete GOP, and dividing by the frame count
    would report an average that no seek ever crosses. }
  n := Key_Count;
  if n < 2 then
      exit(0);
  first := -1;
  last := -1;
  for i := 0 to High(FFrames) do
    if FFrames[i].Key then
      begin
        if first < 0 then
            first := i;
        last := i;
      end;
  if last <= first then
      exit(0);
  Result := (last - first) / (n - 1);
end;

function TPB_Lab.Summary_Line: string;
begin
  Result := Format('pb:seek tested=%d match=%d mismatch=%d max_delta=%d ' +
    'avg_ms=%.1f min_ms=%.1f max_ms=%.1f',
    [FCertified, FMatched, FCertified - FMatched, FMax_Delta, FAvg_Ms, FMin_Ms, FMax_Ms]);
end;

end.
