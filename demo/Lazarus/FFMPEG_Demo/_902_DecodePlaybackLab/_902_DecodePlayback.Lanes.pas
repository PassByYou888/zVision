unit _902_DecodePlayback.Lanes;

{
  DECODE PLAYBACK LAB - THE ENGINE (demo 902, Lazarus/FPC port)
  ============================================================

  WHAT THIS UNIT PRODUCES
  -----------------------
  Four bitstreams over one identical source, and - unlike the comparison labs -
  every decoded picture, not one preview per lane:

    lane 0   x264 ippp    libx264 through Z.FFMPEG.Writer, GOP 12, constant QP
    lane 1   z264 ippp    h264 (Pascal), key interval 12
    lane 2   x264 intra   libx264, key interval 1
    lane 3   z264 intra   TH264_Encoder___, key interval 1

  Each lane decodes its own stream with libavcodec and keeps the 60 pictures the
  decoder handed back, plus a per frame PSNR measured on the decoder's yuv420p
  planes before any colour conversion.  A page can therefore play, scrub and
  step through real decoded frames instead of a single sampled still.

  WHY THE PICTURES ARE KEPT AT 320 x 240
  --------------------------------------
  The demo series authors its footage at that size, and a full lane costs
  60 x 320 x 240 x 4 bytes = 18 MB of rasters.  Four lanes fit comfortably in
  memory, so playback needs no re-decode and no disk access while the window is
  being driven by hand.  The lab still accepts another size (Set_Size) and the
  page reports what it really got.

  WHAT IS MEASURED PER FRAME
  --------------------------
    psnr_y / psnr_u / psnr_v   that picture against the shared 4:2:0 source
    psnr_yuv                   the 4:1:1 weighted combination the RD tables use

  The source planes are produced once, by the same conversion the Pascal
  encoder consumes, so the Pascal lanes are measured against their exact input
  and the FFmpeg lanes against the planes a decoder would see.

  THREAD CONTRACT
  ---------------
  The page creates this object on its worker thread and never keeps a pointer
  to it.  On_Lane is called on that same thread after each lane, and the page
  copies what it needs there; the page only ever reads a lane's rasters after
  it has published that lane as ready, and a published lane is never touched by
  this object again.  When Run returns the worker frees the lab itself, so
  nothing here outlives the thread that built it.

  Port notes (Delphi -> Lazarus/FPC)
  ----------------------------------
  1. The dialect is declared instead of assumed: Delphi has one, Lazarus
     compiles ObjFPC by default, and under ObjFPC this unit fails on pointer
     indexing (the POINTERMATH directive) and on locals that shadow fields.
  2. The clock is Z.Core's Now_MS.  The original multiplied a floating point
     Now by 86400000, which drifts with the timezone bias and is not monotonic.
  3. The planar picture type is aliased once (T264Picture) so the fully
     qualified Z.h264.Image_LIB.TPlanarImage appears in one line only.
}

{$MODE DELPHI}{$H+}
{$POINTERMATH ON}

interface

uses
  SysUtils, Classes, Math, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.MemoryStream, Z.MemoryRaster, Z.DrawEngine, Z.Geometry2D,
  Z.FFMPEG, Z.FFMPEG.Writer, Z.FFMPEG.Reader,
  Z.h264.Types, Z.h264.Image_LIB, Z.h264.Parameters, Z.h264.Encoder;

const
  { The default source size.  The lab itself can be asked for another size
    (Set_Size); these are the numbers the series was designed around, and the
    page still lays itself out against them. }
  SRC_W = 320;
  SRC_H = 240;
  PB_W = SRC_W;
  PB_H = SRC_H;
  PB_FPS = 25;
  PB_FRAMES = 60;

  { One quantiser for every lane: the only setting under which byte counts of
    two different encoders describe the same operating point. }
  PB_QP = 26;
  PB_GOP = 12;

  PB_LANES = 4;

type
  T264Picture = Z.h264.Image_LIB.TPlanarImage;

  TPlayLane = record
    Id: string;
    Family: string;
    Mode: string;
    Encoder: string;
    Knob: string;
    { Key pictures repeat every N frames; 1 means every picture is a key. }
    KeyEvery: Integer;
    Bytes: Int64;
    EncodeMs: Int64;
    DecodeMs: Int64;
    Frames: Integer;
    Decoded: Integer;
    PsnrY: Double;
    PsnrU: Double;
    PsnrV: Double;
    PsnrYuv: Double;
    { Per frame quality, so the page can plot the whole run and not an average
      that hides the I frame spikes. }
    PsnrWorst: Double;
    PsnrBest: Double;
    { Bytes of every picture, from the access unit index.  The sum equals the
      stream length or the index is wrong - that is the check the page and the
      report print, and it costs one pass over the file. }
    FrameBytes: array [0 .. PB_FRAMES - 1] of Int64;
    AuCount: Integer;
    AuOk: Boolean;
    Ok: Boolean;
    Detail: string;
  end;

  TPlayLab = class;

  TPlayStageNotify = procedure(const AText: string; const ANo, ATotal: Integer)
    of object;

  { Called after a lane is decoded, from the thread that runs the lab.  The
    callback receives the lab so the page can copy the pictures while the
    worker still owns them. }
  TPlayLaneNotify = procedure(const AIndex: Integer; ALab: TPlayLab) of object;

  TPlayLab = class
  private
    FWorkDir: string;
    FExePrefix: string;
    FQp: Integer;
    { Everything below the interface is sized by these two, not by the SRC_*
      constants: a lab can be asked for a bigger picture than the default. }
    FWidth: Integer;
    FHeight: Integer;
    FOnStage: TPlayStageNotify;
    FOnLane: TPlayLaneNotify;
    FCancel: Boolean;
    FStageNo: Integer;
    FSrc: array [0 .. PB_FRAMES - 1] of TMRaster;
    FSrcYuv: array [0 .. PB_FRAMES - 1] of T264Picture;
    FDec: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of TMRaster;
    FPn: array [0 .. PB_LANES - 1, 0 .. PB_FRAMES - 1] of Double;
    FLanes: array [0 .. PB_LANES - 1] of TPlayLane;
    FRan: Boolean;

    procedure Stage(const AText: string);
    procedure Init_Lane(const AIndex: Integer; const AId, AFamily, AMode,
      AKnob: string; const AKeyEvery: Integer; const AEncoder: string);
    procedure Build_Source;
    function Stream_Path(const AId: string): string;
    function Encode_FFmpeg(const ACodec, AParams: string; const AGop: Integer;
      const APath: string; out AMs: Int64; out ADetail: string): Int64;
    function Encode_Z264(const AGop: Integer; const APath: string;
      out AMs: Int64; out ADetail: string): Int64;
    procedure Decode_All(const APath: string; const AIndex: Integer);
  public
    constructor Create(const AWorkDir: string);
    destructor Destroy; override;
    { Encodes and decodes every lane once.  A second call returns at once;
      Reset makes it runnable again at a different QP. }
    procedure Run;
    procedure Reset;
    { Fixes the picture size for the next run.  Only legal before Run: the
      per-frame rasters and the 4:2:0 conversions are allocated against it. }
    procedure Set_Size(const AW, AH: Integer);
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
    { Stops between lanes: the lane in flight finishes, because half a stream
      measures nothing. }
    procedure Request_Cancel;
    property Cancelled: Boolean read FCancel;
    property QP: Integer read FQp write FQp;
    property On_Stage: TPlayStageNotify read FOnStage write FOnStage;
    property On_Lane: TPlayLaneNotify read FOnLane write FOnLane;
    property WorkDir: string read FWorkDir;
    property Ran: Boolean read FRan;
    function Lane(const AIndex: Integer): TPlayLane;
    { Picture AN of lane AIndex, as the decoder produced it. }
    function Frame(const AIndex, AN: Integer): TMRaster;
    function Frame_Psnr(const AIndex, AN: Integer): Double;
    function Source_Frame(const AN: Integer): TMRaster;
    { True when this picture was coded as a key picture. }
    function Frame_Is_Key(const AIndex, AN: Integer): Boolean;
  end;

{ The deterministic source picture of the series: a fixed hash texture plus one
  solid block that moves 6 px per frame.  Exported so the page can rebuild the
  same frames for its "error against the source" view without asking the lab. }
procedure Build_Play_Frame(const ARaster: TMRaster; const AIndex: Integer);

{ The same picture at any size; the lab calls this at its own size, and the
  page calls it at the size the lane actually decoded. }
procedure Build_Play_Frame_Size(const ARaster: TMRaster; const AIndex: Integer;
  const AW, AH: Integer);

function Play_Now_MS: Int64;

implementation

{ Monotonic milliseconds.  The original used Trunc(Now * 86400000), which is
  wall clock arithmetic: it jumps on a timezone or DST change and every
  encode/decode duration here is a difference of two readings.  The tick count
  cannot go backwards, so a duration is never negative. }
function Play_Now_MS: Int64;
begin
  Result := Int64(GetTickCount64);
end;

procedure Build_Play_Frame_Size(const ARaster: TMRaster; const AIndex: Integer;
  const AW, AH: Integer);
var
  x, y, v, x0, y2: Integer;
begin
  ARaster.SetSize(AW, AH);
  ARaster.ReadyBits;
  for y := 0 to AH - 1 do
    for x := 0 to AW - 1 do
      begin
        v := ((x * 73856093) xor (y * 19349663)) and $FF;
        v := 26 + (v * 190) div 255;
        ARaster[x, y] := RColor(Byte(v), Byte((v * 7) div 8),
          Byte((v * 5) div 8), 255);
      end;
  { The block is a fixed 80 x 140 pixels in every size: the experiment asks
    what a bigger picture costs the encoder, not what a bigger block costs. }
  x0 := (AIndex * 6) mod Max(16, AW - 80);
  y2 := Min(AH - 8, 180);
  ARaster.FillRect(x0, 40, x0 + 80, y2, TRColor($FFE0B060));
  ARaster.FillRect(x0 + 10, 50, x0 + 70, Min(y2 - 10, 110),
    TRColor($FFFFE070));
end;

procedure Build_Play_Frame(const ARaster: TMRaster; const AIndex: Integer);
begin
  Build_Play_Frame_Size(ARaster, AIndex, SRC_W, SRC_H);
end;

procedure Acc_Plane(const ASrc: PByte; const ASrcStride: Integer;
  const ADst: PByte; const ADstStride: Integer; const AW, AH: Integer;
  var ASumSq: Double);
var
  x, y, d: Integer;
begin
  for y := 0 to AH - 1 do
    for x := 0 to AW - 1 do
      begin
        d := Integer(ASrc[y * ASrcStride + x]) - Integer(ADst[y * ADstStride + x]);
        ASumSq := ASumSq + d * d;
      end;
end;

function Psnr_Of(const ASumSq: Double; const ACount: Int64): Double;
begin
  if ACount <= 0 then
      Exit(0);
  if ASumSq <= 0 then
      Exit(99);
  Result := 10 * Log10(255 * 255 / (ASumSq / ACount));
end;

{ ---------------------------- access unit index ----------------------------- }

{ A picture starts at a VCL NAL whose first_mb_in_slice is zero.  That is one
  bit of the slice header - the Exp-Golomb code for zero is a single 1 - so the
  whole split needs no bit reader, only the first data byte after the NAL
  header.  Non-VCL NALs (SPS, PPS, SEI) belong to the picture that follows
  them, which is why the boundary is the start code *before* the slice. }
function First_Mb_Is_Zero(const AData: TBytes; const ANalStart: Integer): Boolean;
begin
  Result := (ANalStart + 1 < Length(AData)) and
    ((AData[ANalStart + 1] and $80) <> 0);
end;

{ Fills ASizes with the byte length of every access unit, in order.  Returns
  how many were found; the caller checks the count and the sum against the
  file, because an index that does not add up is worse than no index. }
function Index_Access_Units(const APath: string; var ASizes: array of Int64;
  const AMax: Integer): Integer;
var
  FS: TFileStream;
  D: TBytes;
  Len, I, NalStart, CurStart, Vcl, T: Integer;
  ZeroMb: Boolean;
begin
  Result := 0;
  if AMax <= 0 then
      Exit;
  FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
      Len := FS.Size;
      if Len <= 0 then
          Exit;
      SetLength(D, Len);
      FS.ReadBuffer(D[0], Len);
  finally
      FS.Free;
  end;

  CurStart := 0;
  Vcl := 0;
  I := 0;
  while I + 3 < Len do
    begin
      if (D[I] = 0) and (D[I + 1] = 0) and (D[I + 2] = 1) then
        begin
          NalStart := I + 3;
          T := D[NalStart] and $1F;
          if (T >= 1) and (T <= 5) then
            begin
              ZeroMb := First_Mb_Is_Zero(D, NalStart);
              if ZeroMb and (Vcl > 0) then
                begin
                  if Result < AMax then
                      ASizes[Result] := I - CurStart;
                  Inc(Result);
                  CurStart := I;
                  Vcl := 0;
                end;
              Inc(Vcl);
            end;
          Inc(I, 3);
        end
      else
          Inc(I);
    end;

  if (Result < AMax) and (CurStart < Len) then
    begin
      ASizes[Result] := Len - CurStart;
      Inc(Result);
    end;
end;

{ ------------------------------- the lab --------------------------------- }

constructor TPlayLab.Create(const AWorkDir: string);
var
  I, N: Integer;
begin
  inherited Create;
  FWorkDir := IncludeTrailingPathDelimiter(AWorkDir);
  ForceDirectories(FWorkDir);
  { The executable's own name owns every stream file: two demos may share one
    folder without one stream overwriting the other. }
  FExePrefix := ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_';
  FQp := PB_QP;
  FWidth := SRC_W;
  FHeight := SRC_H;
  for N := 0 to PB_FRAMES - 1 do
    begin
      FSrc[N] := TMRaster.Create;
      FSrcYuv[N] := T264Picture.Create(FWidth, FHeight);
      for I := 0 to PB_LANES - 1 do
        begin
          { The rasters are allocated by Assign during decode; creating them
            here only fixes the ownership, so a cancelled run leaks nothing. }
          FDec[I, N] := TMRaster.Create;
          FPn[I, N] := 0;
        end;
    end;
  for I := 0 to PB_LANES - 1 do
      Init_Lane(I, '', '', '', '', 1, '');
end;

procedure TPlayLab.Set_Size(const AW, AH: Integer);
var
  N: Integer;
begin
  { Rasters and 4:2:0 conversions are per frame, so the size is fixed while a
    run is in flight and only takes effect for the next one. }
  if FRan then
      Exit;
  if (AW < 64) or (AH < 48) then
      Exit;
  { 4:2:0 cannot describe an odd edge. }
  FWidth := AW and not 1;
  FHeight := AH and not 1;
  for N := 0 to PB_FRAMES - 1 do
    begin
      DisposeObject(FSrcYuv[N]);
      FSrcYuv[N] := T264Picture.Create(FWidth, FHeight);
    end;
end;

destructor TPlayLab.Destroy;
var
  I, N: Integer;
begin
  for N := 0 to PB_FRAMES - 1 do
    begin
      DisposeObject(FSrc[N]);
      DisposeObject(FSrcYuv[N]);
      for I := 0 to PB_LANES - 1 do
          DisposeObject(FDec[I, N]);
    end;
  inherited Destroy;
end;

procedure TPlayLab.Init_Lane(const AIndex: Integer; const AId, AFamily,
  AMode, AKnob: string; const AKeyEvery: Integer; const AEncoder: string);
begin
  FLanes[AIndex].Id := AId;
  FLanes[AIndex].Family := AFamily;
  FLanes[AIndex].Mode := AMode;
  FLanes[AIndex].Knob := AKnob;
  FLanes[AIndex].Encoder := AEncoder;
  FLanes[AIndex].KeyEvery := Max(1, AKeyEvery);
  FLanes[AIndex].Bytes := 0;
  FLanes[AIndex].EncodeMs := 0;
  FLanes[AIndex].DecodeMs := 0;
  FLanes[AIndex].Frames := 0;
  FLanes[AIndex].Decoded := 0;
  FLanes[AIndex].PsnrY := 0;
  FLanes[AIndex].PsnrU := 0;
  FLanes[AIndex].PsnrV := 0;
  FLanes[AIndex].PsnrYuv := 0;
  FLanes[AIndex].PsnrWorst := 0;
  FLanes[AIndex].PsnrBest := 0;
  FLanes[AIndex].Ok := False;
  FLanes[AIndex].Detail := '';
end;

procedure TPlayLab.Build_Source;
var
  N: Integer;
  Src: T264Picture;
begin
  for N := 0 to PB_FRAMES - 1 do
    begin
      Build_Play_Frame_Size(FSrc[N], N, FWidth, FHeight);
      { One 4:2:0 conversion per frame, shared by the Pascal lanes and by every
        PSNR in this unit.  The library writes U to plane[1] and V to plane[2],
        which is also an AVFrame's layout, so no plane reordering is needed. }
      Src := FSrcYuv[N];
      Src.LoadFromRaster(FSrc[N]);
    end;
end;

function TPlayLab.Stream_Path(const AId: string): string;
begin
  Result := FWorkDir + FExePrefix + AId + '.es';
end;

function TPlayLab.Encode_FFmpeg(const ACodec, AParams: string;
  const AGop: Integer; const APath: string; out AMs: Int64;
  out ADetail: string): Int64;
var
  W: TFFMPEG_Writer;
  Ms: TMS64;
  I: Integer;
  T0: Int64;
begin
  Result := -1;
  AMs := 0;
  ADetail := '';
  Ms := TMS64.CustomCreate(1 shl 20);
  W := TFFMPEG_Writer.Create(Ms);
  try
      { Hardware encoding is off: it is not bit exact, so two runs of the same
        lane would stop being comparable. }
      W.GPU := False;
      if AParams <> '' then
        begin
          if ACodec = 'libx264' then
              W.Addional_Options['x264-params'] := AParams
          else
              W.Addional_Options['x265-params'] := AParams;
        end;
      if not W.OpenCodec(ACodec, FWidth, FHeight, PB_FPS, AGop, 0, 1000000) then
        begin
          ADetail := 'open failed';
          Exit;
        end;
      ADetail := W.GPU_Encoder_Name;
      T0 := Play_Now_MS;
      for I := 0 to PB_FRAMES - 1 do
          if not W.EncodeRaster(FSrc[I]) then
            begin
              ADetail := ADetail + ' encode failed at frame ' + IntToStr(I);
              Exit;
            end;
      W.Flush;
      AMs := Play_Now_MS - T0;
      Result := Ms.Size;
  finally
      DisposeObject(W);
      Ms.SaveToFile(APath);
      DisposeObject(Ms);
  end;
end;

function TPlayLab.Encode_Z264(const AGop: Integer; const APath: string;
  out AMs: Int64; out ADetail: string): Int64;
var
  Param: TEncodingParameters;
  Enc: TH264_Encoder___;
  Buf: PByte;
  Sz: uint32_t;
  Ms: TMS64;
  I: Integer;
  T0: Int64;
begin
  Result := -1;
  AMs := 0;
  ADetail := 'TH264_Encoder___';
  Param := TEncodingParameters.Create(FWidth, FHeight, PB_FPS);
  Ms := TMS64.CustomCreate(1 shl 20);
  Enc := nil;
  Buf := nil;
  try
      Param.SetStreamParams(FWidth, FHeight, PB_FRAMES, PB_FPS);
      Param.QParam := FQp;
      Param.KeyFrameInterval := AGop;
      Param.AnalysisLevel := 2;
      Param.SubpixelMELevel := 2;
      Param.LoopFilterEnabled := True;
      Param.NumReferenceFrames := 1;

      Enc := TH264_Encoder___.Create(Param);
      Buf := GetMemory(FWidth * FHeight * 8);
      T0 := Play_Now_MS;
      for I := 0 to PB_FRAMES - 1 do
        begin
          Enc.EncodeFrame(FSrcYuv[I], Buf, Sz);
          if Sz = 0 then
            begin
              ADetail := ADetail + ' produced an empty access unit at frame ' +
                IntToStr(I);
              Exit;
            end;
          Ms.Write(Buf^, LongInt(Sz));
        end;
      AMs := Play_Now_MS - T0;
      Result := Ms.Size;
  finally
      if Buf <> nil then
          FreeMemory(Buf);
      if Enc <> nil then
          DisposeObject(Enc);
      Ms.SaveToFile(APath);
      DisposeObject(Ms);
      DisposeObject(Param);
  end;
end;

{ Decodes the whole stream into this lane's rasters and measures every picture.
  Sums are accumulated per frame, not per stream, because the page plots the
  former and averages the latter. }
procedure TPlayLab.Decode_All(const APath: string; const AIndex: Integer);
var
  Rd: TFFMPEG_Reader;
  R: TMRaster;
  F: PAVFrame;
  Src: T264Picture;
  { Lane totals, accumulated over every picture. }
  TotY, TotU, TotV: Double;
  { One picture's own error, reset for each frame. }
  SumY, SumU, SumV: Double;
  N: Integer;
  T0: Int64;
  P: Double;
  CntY, CntC: Int64;
  AuCount, I: Integer;
  AuSum: Int64;
begin
  CntY := Int64(FWidth) * FHeight;
  CntC := Int64(FWidth div 2) * (FHeight div 2);

  { Per picture bytes first: the index only reads the file, and its sum has to
    equal what the encoder said it wrote or the split is wrong. }
  for I := 0 to PB_FRAMES - 1 do
      FLanes[AIndex].FrameBytes[I] := 0;
  AuCount := Index_Access_Units(APath, FLanes[AIndex].FrameBytes, PB_FRAMES);
  FLanes[AIndex].AuCount := AuCount;
  AuSum := 0;
  for I := 0 to Min(AuCount, PB_FRAMES) - 1 do
      Inc(AuSum, FLanes[AIndex].FrameBytes[I]);
  FLanes[AIndex].AuOk := (AuCount = PB_FRAMES) and
    ((FLanes[AIndex].Bytes <= 0) or (AuSum = FLanes[AIndex].Bytes));

  TotY := 0;
  TotU := 0;
  TotV := 0;
  SumY := 0;
  SumU := 0;
  SumV := 0;
  N := 0;
  FLanes[AIndex].PsnrWorst := 99;
  FLanes[AIndex].PsnrBest := 0;

  T0 := Play_Now_MS;
  Rd := TFFMPEG_Reader.Create(APath, False);
  R := TMRaster.Create;
  try
      while Rd.ReadFrame(R, False) do
        begin
          F := Rd.Decoded_Frame;
          if F = nil then
            begin
              FLanes[AIndex].Detail := FLanes[AIndex].Detail + ' no decoded frame';
              Break;
            end;
          if N >= PB_FRAMES then
            begin
              FLanes[AIndex].Detail := FLanes[AIndex].Detail +
                ' decoder produced more frames than were encoded';
              Break;
            end;
          if F^.format <> Ord(AV_PIX_FMT_YUV420P) then
            begin
              FLanes[AIndex].Detail := FLanes[AIndex].Detail +
                Format(' decoded format %d is not yuv420p', [F^.format]);
              Break;
            end;

          { The picture itself, kept for playback.  ReadFrame already produced
            the BGRA raster, so this is a copy and not a second decode. }
          FDec[AIndex, N].Assign(R);

          { This frame's own error, against the shared 4:2:0 source. }
          Src := FSrcYuv[N];
          SumY := 0;
          SumU := 0;
          SumV := 0;
          Acc_Plane(Src.plane[0], Src.stride, F^.data[0], F^.linesize[0],
            FWidth, FHeight, SumY);
          Acc_Plane(Src.plane[1], Src.stride_c, F^.data[1], F^.linesize[1],
            FWidth div 2, FHeight div 2, SumU);
          Acc_Plane(Src.plane[2], Src.stride_c, F^.data[2], F^.linesize[2],
            FWidth div 2, FHeight div 2, SumV);
          TotY := TotY + SumY;
          TotU := TotU + SumU;
          TotV := TotV + SumV;

          P := Psnr_Of((4 * SumY / CntY + SumU / CntC + SumV / CntC) / 6, 1);
          FPn[AIndex, N] := P;
          if P < FLanes[AIndex].PsnrWorst then
              FLanes[AIndex].PsnrWorst := P;
          if P > FLanes[AIndex].PsnrBest then
              FLanes[AIndex].PsnrBest := P;

          Inc(N);
        end;

      FLanes[AIndex].Decoded := N;
      FLanes[AIndex].DecodeMs := Play_Now_MS - T0;
      { The lane numbers are the whole-stream means, which is what a table
        should print; the per frame curve is what the page plots. }
      FLanes[AIndex].PsnrY := Psnr_Of(TotY, CntY * Max(1, N));
      FLanes[AIndex].PsnrU := Psnr_Of(TotU, CntC * Max(1, N));
      FLanes[AIndex].PsnrV := Psnr_Of(TotV, CntC * Max(1, N));
      FLanes[AIndex].PsnrYuv := Psnr_Of(
        (4 * TotY / (CntY * Max(1, N)) + TotU / (CntC * Max(1, N)) +
        TotV / (CntC * Max(1, N))) / 6, 1);
      if N = 0 then
        begin
          FLanes[AIndex].PsnrWorst := 0;
          FLanes[AIndex].PsnrBest := 0;
        end;
  finally
      DisposeObject(R);
      DisposeObject(Rd);
  end;
end;

procedure TPlayLab.Stage(const AText: string);
begin
  Inc(FStageNo);
  if Assigned(FOnStage) then
      FOnStage(AText, FStageNo, 1 + PB_LANES + 1);
end;

procedure TPlayLab.Request_Cancel;
begin
  FCancel := True;
end;

procedure TPlayLab.Reset;
begin
  FRan := False;
  FCancel := False;
  FStageNo := 0;
end;

procedure TPlayLab.Run;
var
  Qp: string;
  Gop: string;
  B: Int64;
  Detail: string;
begin
  if FRan then
      Exit;
  FRan := True;
  FStageNo := 0;
  Qp := IntToStr(FQp);
  Gop := IntToStr(PB_GOP);

  Stage('rendering the source frames');
  Build_Source;

  { Lane 0 first: it is the cheapest stream here, so the page has something to
    play while the three slower encoders are still working. }
  if FCancel then Exit;
  Stage('x264 ippp, libx264 QP ' + Qp);
  Init_Lane(0, 'x264 ippp', 'H.264', 'IPPP', 'QP ' + Qp + ' / gop ' + Gop,
    PB_GOP, 'libx264');
  FLanes[0].Frames := PB_FRAMES;
  B := Encode_FFmpeg('libx264',
    'qp=' + Qp + ':keyint=' + Gop + ':min-keyint=' + Gop +
    ':scenecut=0:threads=1', PB_GOP, Stream_Path('x264_ippp'),
    FLanes[0].EncodeMs, Detail);
  if B <= 0 then
      FLanes[0].Detail := Detail
  else
    begin
      FLanes[0].Bytes := B;
      Decode_All(Stream_Path('x264_ippp'), 0);
      FLanes[0].Ok := (FLanes[0].Decoded = PB_FRAMES) and (FLanes[0].Detail = '');
    end;
  if Assigned(FOnLane) then
      FOnLane(0, Self);

  if FCancel then Exit;
  Stage('z264 ippp, h264 (Pascal)');
  Init_Lane(1, 'z264 ippp', 'H.264', 'IPPP', 'QP ' + Qp + ' / key ' + Gop,
    PB_GOP, 'Pascal');
  FLanes[1].Frames := PB_FRAMES;
  B := Encode_Z264(PB_GOP, Stream_Path('z264_ippp'), FLanes[1].EncodeMs, Detail);
  if B <= 0 then
      FLanes[1].Detail := Detail
  else
    begin
      FLanes[1].Bytes := B;
      Decode_All(Stream_Path('z264_ippp'), 1);
      FLanes[1].Ok := (FLanes[1].Decoded = PB_FRAMES) and (FLanes[1].Detail = '');
    end;
  if Assigned(FOnLane) then
      FOnLane(1, Self);

  if FCancel then Exit;
  Stage('x264 intra, every picture coded intra');
  Init_Lane(2, 'x264 intra', 'H.264', 'intra', 'QP ' + Qp + ' / key 1', 1,
    'libx264');
  FLanes[2].Frames := PB_FRAMES;
  B := Encode_FFmpeg('libx264',
    'qp=' + Qp + ':keyint=1:min-keyint=1:scenecut=0:threads=1', 1,
    Stream_Path('x264_intra'), FLanes[2].EncodeMs, Detail);
  if B <= 0 then
      FLanes[2].Detail := Detail
  else
    begin
      FLanes[2].Bytes := B;
      Decode_All(Stream_Path('x264_intra'), 2);
      FLanes[2].Ok := (FLanes[2].Decoded = PB_FRAMES) and (FLanes[2].Detail = '');
    end;
  if Assigned(FOnLane) then
      FOnLane(2, Self);

  if FCancel then Exit;
  Stage('z264 intra, key interval 1');
  Init_Lane(3, 'z264 intra', 'H.264', 'intra', 'QP ' + Qp + ' / key 1', 1,
    'Pascal');
  FLanes[3].Frames := PB_FRAMES;
  B := Encode_Z264(1, Stream_Path('z264_intra'), FLanes[3].EncodeMs, Detail);
  if B <= 0 then
      FLanes[3].Detail := Detail
  else
    begin
      FLanes[3].Bytes := B;
      Decode_All(Stream_Path('z264_intra'), 3);
      FLanes[3].Ok := (FLanes[3].Decoded = PB_FRAMES) and (FLanes[3].Detail = '');
    end;
  if Assigned(FOnLane) then
      FOnLane(3, Self);

  if FCancel then Exit;
  Stage('done');
end;

function TPlayLab.Lane(const AIndex: Integer): TPlayLane;
begin
  Result := FLanes[AIndex];
end;

function TPlayLab.Frame(const AIndex, AN: Integer): TMRaster;
begin
  if (AIndex < 0) or (AIndex >= PB_LANES) or (AN < 0) or (AN >= PB_FRAMES) then
      Exit(nil);
  Result := FDec[AIndex, AN];
end;

function TPlayLab.Frame_Psnr(const AIndex, AN: Integer): Double;
begin
  if (AIndex < 0) or (AIndex >= PB_LANES) or (AN < 0) or (AN >= PB_FRAMES) then
      Exit(0);
  Result := FPn[AIndex, AN];
end;

function TPlayLab.Source_Frame(const AN: Integer): TMRaster;
begin
  if (AN < 0) or (AN >= PB_FRAMES) then
      Exit(nil);
  Result := FSrc[AN];
end;

function TPlayLab.Frame_Is_Key(const AIndex, AN: Integer): Boolean;
begin
  Result := False;
  if (AIndex < 0) or (AIndex >= PB_LANES) then
      Exit;
  Result := (FLanes[AIndex].KeyEvery <= 1) or (AN mod FLanes[AIndex].KeyEvery = 0);
end;

end.
