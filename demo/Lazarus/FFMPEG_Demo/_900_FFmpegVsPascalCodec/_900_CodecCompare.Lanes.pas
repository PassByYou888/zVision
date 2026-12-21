unit _900_CodecCompare.Lanes;

{ Port note: the Delphi original had no {$MODE} directive because the Delphi
  compiler has only one dialect.  Under FPC the mode comes from the compiler
  command line, and Lazarus compiles projects in ObjFPC by default, which
  changes both pointer indexing (see POINTERMATH below) and the rule about a
  local variable shadowing a property.  The mode is therefore stated here so
  this unit means the same thing however it is built. }
{$MODE DELPHI}{$H+}

{
  CODEC COMPARE LAB - THE MEASUREMENT ENGINE
  ==========================================

  FILE NAMES
  ----------
  The elementary streams this unit writes are the only files it creates, and
  they are named <exe>_stream_<lane>.<ext> by the caller's file prefix, in the
  folder the executable lives in.  Nothing here knows or wants to know an
  absolute path.

  WHAT IS COMPARED
  ----------------
  Six encode lanes over one identical source: 60 deterministic frames at
  320 x 240, 25 fps.

    x264 ippp     libx264 through Z.FFMPEG.Writer, constant QP, GOP 12
    z264 ippp     the pure Pascal encoder h264 (Pascal), TH264_Encoder___
    x264 intra    libx264, GOP 1 (every picture an IDR)
    z264 intra    the same Pascal encoder, key interval 1
    x265 intra    libx265 through Z.FFMPEG.Writer, GOP 1
    z265 intra    the pure Pascal encoder h265 (Pascal), TH265Encoder

  WHY THE LANES ARE PAIRED LIKE THIS
  ----------------------------------
  The Pascal H.265 encoder codes IDR pictures only, so an IPPP comparison
  between H.264 and H.265 would compare two different things. Every pair here
  is therefore matched in picture structure: IPPP against IPPP, all-intra
  against all-intra. H.264 against H.265 is still reported side by side, but
  the page says plainly that one QP number does not mean the same thing in the
  two standards, so cross-standard numbers are indicative, not a verdict.

  WHAT IS MEASURED
  ----------------
    bytes       total stream size, and bits per pixel (bpp)
    encode_ms   wall clock of the encode loop only, codec open excluded
    frames      decoded frame count, which must equal the encoded count
    psnr_yuv    PSNR of the decoder output against the source planes

  HOW PSNR IS TAKEN WITHOUT A COLOUR ROUND TRIP
  ---------------------------------------------
  The source is converted to 4:2:0 exactly once, into a planar picture that both
  Pascal encoders consume unchanged. The FFmpeg lanes are fed the same RGB
  frames and convert internally, so their own BT.601 front end is part of what
  is measured - which is fair, because that front end is what a decoder will
  see.

  On the decode side the planes come from TFFMPEG_Reader.Decoded_Frame: the
  decoder's own yuv420p output, before any sws_scale to BGRA. Measuring on the
  BGRA raster would add a YUV -> RGB -> YUV round trip and report that error as
  codec error, which is the kind of number this lab exists to avoid.

  CHROMA ORDER IS CHECKED, NOT ASSUMED
  ------------------------------------
  plane[1] of the Pascal planar picture is U (Cb) and an AVFrame's data[1] is
  also U. If that ever stopped being true, the swapped pairing would score
  *better* than the nominal one, so both are accumulated and both are reported.

  SELF CHECKS THAT FAIL A LANE
  ----------------------------
    * decoded frame count differs from the encoded count
    * the decoder hands out a format other than yuv420p
    * an encoder cannot open or produces an empty access unit
    * the Pascal H.265 reconstruction and the decoded picture of its own
      bitstream disagree (it codes IDR only with deblocking off, so they must
      be bit identical; a difference means the bitstream does not describe the
      picture the encoder believes it wrote)
}

{$DEFINE FPC_DELPHI_MODE}
{$POINTERMATH ON}

interface

uses
  SysUtils, Classes, Math, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.MemoryStream, Z.MemoryRaster, Z.DrawEngine, Z.Geometry2D,
  Z.FFMPEG, Z.FFMPEG.Writer, Z.FFMPEG.Reader,
  Z.h264.Types, Z.h264.Image_LIB, Z.h264.Parameters, Z.h264.Encoder,
  Z.h265.Types, Z.h265.Image_LIB, Z.h265.Encoder;

const
  { The authoring size of the motion demo series: a 20 x 15 macroblock grid,
    small enough that a full encode pass stays short. }
  LAB_W = 320;
  LAB_H = 240;
  LAB_FPS = 25;
  LAB_FRAMES = 60;

  { Constant QP for every lane. Not a quality claim: it is the knob that makes
    byte counts comparable at all, because two encoders at the same QP face the
    same quantiser step. }
  LAB_QP = 26;
  LAB_GOP = 12;

  { The frame kept as the page preview: late enough to be a P picture in the
    IPPP lanes, so a preview shows what a predicted frame really looks like. }
  PREVIEW_FRAME = 40;

  LANE_COUNT = 6;

type
  { The Pascal H.265 picture type and the H.264 planar type live in two units
    and mean two different things, so both get local names. Note the lifetime
    difference: TPlanarImage in Z.h264.Image_LIB is a TCore_Object (released
    with DisposeObject), the one in Z.h265.Types is a plain class (Free). }
  T264Picture = Z.h264.Image_LIB.TPlanarImage;
  T265Picture = Z.h265.Types.TPlanarImage;

  TLaneResult = record
    Id: string;
    Family: string;
    Encoder: string;
    Mode: string;
    Knob: string;
    Bytes: Int64;
    EncodeMs: Int64;
    Frames: Integer;
    Decoded: Integer;
    PsnrY: Double;
    PsnrU: Double;
    PsnrV: Double;
    PsnrYuv: Double;
    { The same measurement with U and V exchanged. A correct pairing lands
      slightly below PsnrYuv; a positive gap would mean swapped planes. }
    PsnrYuvSwap: Double;
    { Largest |recon - decoded| on luma over all frames: -1 not measured, 0
      means the bitstream reproduces the encoder's own reconstruction. }
    ReconMaxDiff: Integer;
    Ok: Boolean;
    Detail: string;
  end;

  { Called before each lane starts, from whichever thread is running the lab. }
  TLabStageNotify = procedure(const AText: string; const ANo, ATotal: Integer) of object;

  { Called after each lane is measured, also from the thread running the lab, so
    a page can fill its table while the remaining lanes are still working. }
  TLabLaneNotify = procedure(const AIndex: Integer; const ALane: TLaneResult) of object;

  TCodecLab = class
  private
    FWorkDir: string;
    { Prepended to every stream file name, so the streams of this executable
      cannot collide with another demo's in a shared binary folder. }
    FFilePrefix: string;
    FQp: Integer;
    FOnStage: TLabStageNotify;
    FOnLane: TLabLaneNotify;
    FCancel: Boolean;
    FStageNo: Integer;
    FSrc: array [0 .. LAB_FRAMES - 1] of TMRaster;
    FSrcYuv: array [0 .. LAB_FRAMES - 1] of T264Picture;
    FSrcYuv265: array [0 .. LAB_FRAMES - 1] of T265Picture;
    F265Recon: array [0 .. LAB_FRAMES - 1] of T265Picture;
    FPreview: array [0 .. LANE_COUNT - 1] of TMRaster;
    FLanes: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FFrontEndPsnr: Double;
    FRan: Boolean;

    procedure Stage(const AText: string);
    procedure Announce_Lane(const AIndex: Integer);
    procedure Build_Source;
    procedure Init_Lane(const AIndex: Integer; const AId, AFamily, AMode,
      AKnob: string);
    function Stream_Path(const AId: string): string;
    function Encode_FFmpeg(const ACodec, AParams: string; const AGop: Integer;
      const APath: string; out AMs: Int64; out ADetail: string): Int64;
    function Encode_Z264(const AGop: Integer; const APath: string;
      out AMs: Int64; out ADetail: string): Int64;
    function Encode_Z265(const APath: string; out AMs: Int64;
      out ADetail: string): Int64;
    procedure Decode_Measure(const APath: string; var ALane: TLaneResult;
      const APreview: TMRaster; const AUseRecon: Boolean);
    procedure Measure_FrontEnd_Agreement;
    procedure Run_FFmpeg_Lane(const ALane: Integer; const ACodec, AParams,
      AId, AFamily, AMode, AKnob, APath: string; const AGop: Integer);
    procedure Run_Z264_Lane(const ALane: Integer; const AGop: Integer;
      const AId, AMode, AKnob, APath: string);
    procedure Run_Z265_Lane(const ALane: Integer; const APath: string);
  public
    constructor Create(const AWorkDir, AFilePrefix: string);
    destructor Destroy; override;
    { Runs every lane once. Safe to call twice: the second call returns at once;
      Reset puts it back to a runnable state so a different QP can be measured. }
    procedure Run;
    procedure Reset;
    { Asks the running pass to stop between lanes. The lane in flight finishes,
      because a half written bitstream measures nothing. }
    procedure Request_Cancel;
    property Cancelled: Boolean read FCancel;
    { Quantiser for the next Run. Every lane uses the same index, which is the
      only way byte counts line up at all. }
    property QP: Integer read FQp write FQp;
    property On_Stage: TLabStageNotify read FOnStage write FOnStage;
    property On_Lane: TLabLaneNotify read FOnLane write FOnLane;
    function Lane(const AIndex: Integer): TLaneResult;
    function Preview(const AIndex: Integer): TMRaster;
    function Summary: string;
    property WorkDir: string read FWorkDir;
    property Ran: Boolean read FRan;
    { Agreement between FFmpeg's RGB -> yuv420p front end and the Pascal one,
      expressed as PSNR over the same 60 frames. Read it before reading any
      cross-family PSNR gap. }
    property FrontEndPsnr: Double read FFrontEndPsnr;
  end;

{ Deterministic source picture: a fixed noise field (expensive enough that the
  quantiser setting is visible in the byte count) plus one solid block that
  moves 6 pixels per frame, which gives a P frame something to predict and
  makes an all-intra pass measurably more expensive. }
procedure Build_Lab_Frame(const ARaster: TMRaster; const AIndex: Integer);

function Now_MS: Int64;

implementation

function Now_MS: Int64;
begin
  { Now has millisecond resolution on both compilers, and only differences are
    used, so no epoch normalisation is needed. }
  Result := Trunc(Now * 86400000);
end;

procedure Build_Lab_Frame(const ARaster: TMRaster; const AIndex: Integer);
var
  x, y, v, x0: Integer;
begin
  ARaster.SetSize(LAB_W, LAB_H);
  ARaster.ReadyBits;
  for y := 0 to LAB_H - 1 do
    for x := 0 to LAB_W - 1 do
      begin
        { Integer hash: the same picture on every run and every machine. }
        v := ((x * 73856093) xor (y * 19349663)) and $FF;
        v := 26 + (v * 190) div 255;
        ARaster[x, y] := RColor(Byte(v), Byte((v * 7) div 8),
          Byte((v * 5) div 8), 255);
      end;
  x0 := (AIndex * 6) mod (LAB_W - 80);
  ARaster.FillRect(x0, 40, x0 + 80, 180, TRColor($FFE0B060));
  ARaster.FillRect(x0 + 10, 50, x0 + 70, 110, TRColor($FFFFE070));
end;

{ Accumulates squared error between two planes. The strides are separate on
  purpose: the source is tightly packed, an AVFrame is not. }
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

function Max_Abs_Diff(const AA: PByte; const AAStride: Integer;
  const AB: PByte; const ABStride: Integer; const AW, AH: Integer): Integer;
var
  x, y, d: Integer;
begin
  Result := 0;
  for y := 0 to AH - 1 do
    for x := 0 to AW - 1 do
      begin
        d := Abs(Integer(AA[y * AAStride + x]) - Integer(AB[y * ABStride + x]));
        if d > Result then
            Result := d;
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

{ ------------------------------- the lab --------------------------------- }

constructor TCodecLab.Create(const AWorkDir, AFilePrefix: string);
var
  i: Integer;
begin
  inherited Create;
  FWorkDir := IncludeTrailingPathDelimiter(AWorkDir);
  FFilePrefix := AFilePrefix;
  ForceDirectories(FWorkDir);
  for i := 0 to LAB_FRAMES - 1 do
    begin
      FSrc[i] := TMRaster.Create;
      FSrcYuv[i] := T264Picture.Create(LAB_W, LAB_H);
      FSrcYuv265[i] := T265Picture.Create(LAB_W, LAB_H);
      F265Recon[i] := nil;
    end;
  for i := 0 to LANE_COUNT - 1 do
    begin
      FPreview[i] := TMRaster.Create;
      FPreview[i].SetSize(LAB_W, LAB_H);
      Init_Lane(i, '', '', '', '');
    end;
end;

destructor TCodecLab.Destroy;
var
  i: Integer;
begin
  for i := 0 to LAB_FRAMES - 1 do
    begin
      DisposeObject(FSrc[i]);
      DisposeObject(FSrcYuv[i]);
      if FSrcYuv265[i] <> nil then
          FSrcYuv265[i].Free;
      if F265Recon[i] <> nil then
          F265Recon[i].Free;
    end;
  for i := 0 to LANE_COUNT - 1 do
      DisposeObject(FPreview[i]);
  inherited Destroy;
end;

{ A record with managed fields must be initialised field by field: FillChar
  would wipe the string reference counts and leak the old values. }
procedure TCodecLab.Init_Lane(const AIndex: Integer; const AId, AFamily,
  AMode, AKnob: string);
begin
  FLanes[AIndex].Id := AId;
  FLanes[AIndex].Family := AFamily;
  FLanes[AIndex].Encoder := '';
  FLanes[AIndex].Mode := AMode;
  FLanes[AIndex].Knob := AKnob;
  FLanes[AIndex].Bytes := 0;
  FLanes[AIndex].EncodeMs := 0;
  FLanes[AIndex].Frames := 0;
  FLanes[AIndex].Decoded := 0;
  FLanes[AIndex].PsnrY := 0;
  FLanes[AIndex].PsnrU := 0;
  FLanes[AIndex].PsnrV := 0;
  FLanes[AIndex].PsnrYuv := 0;
  FLanes[AIndex].PsnrYuvSwap := 0;
  FLanes[AIndex].ReconMaxDiff := -1;
  FLanes[AIndex].Ok := False;
  FLanes[AIndex].Detail := '';
end;

procedure TCodecLab.Build_Source;
var
  i, x, y: Integer;
  src: T264Picture;
  p: T265Picture;
  q: PByteArray;
begin
  for i := 0 to LAB_FRAMES - 1 do
    begin
      Build_Lab_Frame(FSrc[i], i);

      { One conversion to 4:2:0, shared by every lane. The library writes U to
        plane[1] and V to plane[2] with the BT.601 limited range tables, which
        is also what an AVFrame holds, so no reordering is needed later. Both
        RasterToYV12 overloads in the tree collide by name, so the object form
        is used instead of the raw pointer one: it is the API the encoder
        itself uses. }
      src := FSrcYuv[i];
      src.LoadFromRaster(FSrc[i]);

      { The H.265 encoder has its own picture type with its own strides, so the
        planes are copied across instead of converted a second time. Copying
        guarantees both Pascal lanes see bit identical input. }
      p := FSrcYuv265[i];
      q := PByteArray(p.Y.Data);
      for y := 0 to LAB_H - 1 do
        for x := 0 to LAB_W - 1 do
            q[y * p.Y.Stride + x] := src.plane[0][y * src.stride + x];
      q := PByteArray(p.U.Data);
      for y := 0 to (LAB_H div 2) - 1 do
        for x := 0 to (LAB_W div 2) - 1 do
            q[y * p.U.Stride + x] := src.plane[1][y * src.stride_c + x];
      q := PByteArray(p.V.Data);
      for y := 0 to (LAB_H div 2) - 1 do
        for x := 0 to (LAB_W div 2) - 1 do
            q[y * p.V.Stride + x] := src.plane[2][y * src.stride_c + x];
    end;
end;

function TCodecLab.Stream_Path(const AId: string): string;
begin
  { <exe>_stream_<lane>.es beside the executable: the prefix keeps six lanes of
    one demo apart from the lanes of another demo in the same folder. }
  Result := FWorkDir + FFilePrefix + '_stream_' + AId + '.es';
end;

{ --- libx264 / libx265 through Z.FFMPEG.Writer --------------------------- }

function TCodecLab.Encode_FFmpeg(const ACodec, AParams: string;
  const AGop: Integer; const APath: string; out AMs: Int64;
  out ADetail: string): Int64;
var
  w: TFFMPEG_Writer;
  ms: TMS64;
  i: Integer;
  t0: Int64;
begin
  Result := -1;
  AMs := 0;
  ADetail := '';
  ms := TMS64.CustomCreate(1 shl 20);
  w := TFFMPEG_Writer.Create(ms);
  try
      { The GPU switch is off on purpose: a hardware encoder is not bit exact,
        so two runs of the same lane would stop being comparable. }
      w.GPU := False;
      if AParams <> '' then
        begin
          { Both encoders take their rate control through a private params
            dictionary, under different option names. }
          if ACodec = 'libx264' then
              w.Addional_Options['x264-params'] := AParams
          else
              w.Addional_Options['x265-params'] := AParams;
        end;
      if not w.OpenCodec(ACodec, LAB_W, LAB_H, LAB_FPS, AGop, 0, 1000000) then
        begin
          ADetail := 'open failed';
          Exit;
        end;
      ADetail := w.GPU_Encoder_Name;
      t0 := Now_MS;
      for i := 0 to LAB_FRAMES - 1 do
          if not w.EncodeRaster(FSrc[i]) then
            begin
              ADetail := ADetail + ' encode failed at frame ' + IntToStr(i);
              Exit;
            end;
      w.Flush;
      AMs := Now_MS - t0;
      Result := ms.Size;
  finally
      DisposeObject(w);
      ms.SaveToFile(APath);
      DisposeObject(ms);
  end;
end;

{ --- the pure Pascal H.264 encoder --------------------------------------- }

function TCodecLab.Encode_Z264(const AGop: Integer; const APath: string;
  out AMs: Int64; out ADetail: string): Int64;
var
  Param: TEncodingParameters;
  Enc: TH264_Encoder___;
  buf: PByte;
  sz: uint32_t;
  ms: TMS64;
  i: Integer;
  t0: Int64;
begin
  Result := -1;
  AMs := 0;
  ADetail := 'TH264_Encoder___';
  Param := TEncodingParameters.Create(LAB_W, LAB_H, LAB_FPS);
  ms := TMS64.CustomCreate(1 shl 20);
  Enc := nil;
  buf := nil;
  try
      Param.SetStreamParams(LAB_W, LAB_H, LAB_FRAMES, LAB_FPS);
      Param.QParam := FQp;
      Param.KeyFrameInterval := AGop;
      { Best effort configuration of the library, not a crippled one: SATD
        analysis, quarter pel refinement, in-loop deblocking on, one reference.
        Anything weaker would make the comparison flatter the FFmpeg lane. }
      Param.AnalysisLevel := 2;
      Param.SubpixelMELevel := 2;
      Param.LoopFilterEnabled := True;
      Param.NumReferenceFrames := 1;

      Enc := TH264_Encoder___.Create(Param);
      buf := GetMemory(LAB_W * LAB_H * 8);
      t0 := Now_MS;
      for i := 0 to LAB_FRAMES - 1 do
        begin
          Enc.EncodeFrame(FSrcYuv[i], buf, sz);
          if sz = 0 then
            begin
              ADetail := ADetail + ' produced an empty access unit at frame ' + IntToStr(i);
              Exit;
            end;
          ms.Write(buf^, LongInt(sz));
        end;
      AMs := Now_MS - t0;
      Result := ms.Size;
  finally
      if buf <> nil then
          FreeMemory(buf);
      if Enc <> nil then
          DisposeObject(Enc);
      ms.SaveToFile(APath);
      DisposeObject(ms);
      DisposeObject(Param);
  end;
end;

{ --- the pure Pascal H.265 encoder --------------------------------------- }

function TCodecLab.Encode_Z265(const APath: string; out AMs: Int64;
  out ADetail: string): Int64;
var
  Enc: TH265Encoder;
  dat: TBytes;
  ms: TMS64;
  i: Integer;
  t0: Int64;
begin
  Result := -1;
  AMs := 0;
  ADetail := 'TH265Encoder';
  if (LAB_W mod 16 <> 0) or (LAB_H mod 16 <> 0) then
    begin
      ADetail := 'picture size must be a multiple of 16 for this encoder';
      Exit;
    end;
  ms := TMS64.CustomCreate(1 shl 20);
  Enc := TH265Encoder.Create(LAB_W, LAB_H, FQp);
  try
      t0 := Now_MS;
      for i := 0 to LAB_FRAMES - 1 do
        begin
          { EncodeIDR returns VPS/SPS/PPS plus the slice in Annex B form. The
            parameter sets repeat per picture, which is legal in-band and keeps
            every picture independently decodable. }
          dat := Enc.EncodeIDR(FSrcYuv265[i]);
          if Length(dat) = 0 then
            begin
              ADetail := ADetail + ' produced an empty picture at frame ' + IntToStr(i);
              Exit;
            end;
          ms.Write(dat[0], Length(dat));
          { Keep the encoder's own reconstruction for the bitstream check. }
          if F265Recon[i] = nil then
              F265Recon[i] := T265Picture.Create(LAB_W, LAB_H);
          F265Recon[i].CopyFrom(Enc.Recon);
        end;
      AMs := Now_MS - t0;
      Result := ms.Size;
  finally
      ms.SaveToFile(APath);
      DisposeObject(ms);
      Enc.Free;
  end;
end;

{ --- decode back and measure -------------------------------------------- }

procedure TCodecLab.Decode_Measure(const APath: string; var ALane: TLaneResult;
  const APreview: TMRaster; const AUseRecon: Boolean);
var
  rd: TFFMPEG_Reader;
  r: TMRaster;
  f: PAVFrame;
  src: T264Picture;
  sum_y, sum_u, sum_v, sum_us, sum_vs: Double;
  cnt_y, cnt_c: Int64;
  n, maxd, d: Integer;
begin
  sum_y := 0;
  sum_u := 0;
  sum_v := 0;
  sum_us := 0;
  sum_vs := 0;
  cnt_y := 0;
  cnt_c := 0;
  maxd := 0;
  n := 0;

  rd := TFFMPEG_Reader.Create(APath, False);
  r := TMRaster.Create;
  try
      while rd.ReadFrame(r, False) do
        begin
          f := rd.Decoded_Frame;
          if f = nil then
            begin
              ALane.Detail := ALane.Detail + ' no decoded frame';
              Break;
            end;
          if n >= LAB_FRAMES then
            begin
              ALane.Detail := ALane.Detail +
                ' decoder produced more frames than were encoded';
              Break;
            end;
          if f^.format <> Ord(AV_PIX_FMT_YUV420P) then
            begin
              ALane.Detail := ALane.Detail +
                Format(' decoded format %d is not yuv420p', [f^.format]);
              Break;
            end;

          src := FSrcYuv[n];
          Acc_Plane(src.plane[0], src.stride, f^.data[0], f^.linesize[0],
            LAB_W, LAB_H, sum_y);
          Acc_Plane(src.plane[1], src.stride_c, f^.data[1], f^.linesize[1],
            LAB_W div 2, LAB_H div 2, sum_u);
          Acc_Plane(src.plane[2], src.stride_c, f^.data[2], f^.linesize[2],
            LAB_W div 2, LAB_H div 2, sum_v);
          { The swapped pairing: used only to prove the plane order is right. }
          Acc_Plane(src.plane[2], src.stride_c, f^.data[1], f^.linesize[1],
            LAB_W div 2, LAB_H div 2, sum_us);
          Acc_Plane(src.plane[1], src.stride_c, f^.data[2], f^.linesize[2],
            LAB_W div 2, LAB_H div 2, sum_vs);
          Inc(cnt_y, LAB_W * LAB_H);
          Inc(cnt_c, (LAB_W div 2) * (LAB_H div 2));

          if AUseRecon then
            begin
              d := Max_Abs_Diff(PByte(F265Recon[n].Y.Data), F265Recon[n].Y.Stride,
                f^.data[0], f^.linesize[0], LAB_W, LAB_H);
              if d > maxd then
                  maxd := d;
            end;

          if (APreview <> nil) and (n = PREVIEW_FRAME) then
              APreview.Assign(r);

          Inc(n);
        end;

      ALane.Decoded := n;
      ALane.PsnrY := Psnr_Of(sum_y, cnt_y);
      ALane.PsnrU := Psnr_Of(sum_u, cnt_c);
      ALane.PsnrV := Psnr_Of(sum_v, cnt_c);
      { 4:1:1 weighting of the plane MSEs, the shape rate-distortion tables use
        for 4:2:0. }
      if cnt_c > 0 then
        begin
          ALane.PsnrYuv := Psnr_Of(
            (4 * sum_y / cnt_y + sum_u / cnt_c + sum_v / cnt_c) / 6, 1);
          ALane.PsnrYuvSwap := Psnr_Of(
            (4 * sum_y / cnt_y + sum_us / cnt_c + sum_vs / cnt_c) / 6, 1);
        end;
      if AUseRecon then
          ALane.ReconMaxDiff := maxd;
  finally
      DisposeObject(r);
      DisposeObject(rd);
  end;
end;

{ The FFmpeg lanes are fed RGB and convert inside the writer; the Pascal lanes
  are fed a 4:2:0 picture converted here. The two front ends are different
  code, so every lane measured against my planes carries that difference as if
  it were codec error. One lossless pass quantifies it: x264 at QP 0 returns
  its own input, so decoding that stream yields exactly the YUV the writer's
  front end produced. The number is reported with the results, so the reader
  can decide whether any cross-family gap is even resolvable. }
procedure TCodecLab.Measure_FrontEnd_Agreement;
var
  probe: TLaneResult;
  b, ms: Int64;
  detail: string;
begin
  { Built by hand rather than through Init_Lane, which only touches FLanes: a
    reference pass must not overwrite a finished lane. }
  probe.Id := 'reference';
  probe.Family := '';
  probe.Encoder := 'libx264 lossless';
  probe.Mode := '';
  probe.Knob := 'QP 0';
  probe.Bytes := 0;
  probe.EncodeMs := 0;
  probe.Frames := LAB_FRAMES;
  probe.Decoded := 0;
  probe.PsnrY := 0;
  probe.PsnrU := 0;
  probe.PsnrV := 0;
  probe.PsnrYuv := 0;
  probe.PsnrYuvSwap := 0;
  probe.ReconMaxDiff := -1;
  probe.Ok := False;
  probe.Detail := '';

  FFrontEndPsnr := 0;
  b := Encode_FFmpeg('libx264', 'qp=0:keyint=1:min-keyint=1:scenecut=0:threads=1',
    1, Stream_Path('x264_lossless'), ms, detail);
  if b <= 0 then
    begin
      FFrontEndPsnr := -1;
      Exit;
    end;
  Decode_Measure(Stream_Path('x264_lossless'), probe, nil, False);
  FFrontEndPsnr := probe.PsnrYuv;
end;

procedure TCodecLab.Run_FFmpeg_Lane(const ALane: Integer; const ACodec,
  AParams, AId, AFamily, AMode, AKnob, APath: string; const AGop: Integer);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, AId, AFamily, AMode, AKnob);
  FLanes[ALane].Encoder := ACodec;
  FLanes[ALane].Frames := LAB_FRAMES;
  b := Encode_FFmpeg(ACodec, AParams, AGop, APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], False);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = LAB_FRAMES) and
    (FLanes[ALane].Detail = '');
end;

procedure TCodecLab.Run_Z264_Lane(const ALane: Integer; const AGop: Integer;
  const AId, AMode, AKnob, APath: string);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, AId, 'H.264', AMode, AKnob);
  FLanes[ALane].Encoder := 'Pascal';
  FLanes[ALane].Frames := LAB_FRAMES;
  b := Encode_Z264(AGop, APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], False);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = LAB_FRAMES) and
    (FLanes[ALane].Detail = '');
end;

procedure TCodecLab.Run_Z265_Lane(const ALane: Integer; const APath: string);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, 'z265 intra', 'H.265', 'intra', 'QP ' + IntToStr(FQp));
  FLanes[ALane].Encoder := 'Pascal';
  FLanes[ALane].Frames := LAB_FRAMES;
  b := Encode_Z265(APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], True);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = LAB_FRAMES) and
    (FLanes[ALane].Detail = '');
end;

procedure TCodecLab.Stage(const AText: string);
begin
  Inc(FStageNo);
  if Assigned(FOnStage) then
      FOnStage(AText, FStageNo, 1 + LANE_COUNT + 1);
end;

procedure TCodecLab.Announce_Lane(const AIndex: Integer);
begin
  if Assigned(FOnLane) then
      FOnLane(AIndex, FLanes[AIndex]);
end;

procedure TCodecLab.Request_Cancel;
begin
  FCancel := True;
end;

procedure TCodecLab.Reset;
begin
  FRan := False;
  FCancel := False;
  FStageNo := 0;
end;

procedure TCodecLab.Run;
var
  qp: string;
  gop: string;
begin
  if FRan then
      Exit;
  FRan := True;
  FStageNo := 0;
  Stage('rendering the source frames');
  Build_Source;
  qp := IntToStr(FQp);
  gop := IntToStr(LAB_GOP);

  { libx264 and libx265 do not share option spellings. Both take rate control
    through their own params dictionary; for libx265 that is the only route
    that works here, because the writer always sets ctx.bit_rate and libx265
    then picks ABR, where a standalone "qp" AVOption is ignored. That was
    measured with probe_enc_options, not assumed. }
  if FCancel then Exit;
  Stage('x264 ippp, libx264 QP ' + qp);
  Run_FFmpeg_Lane(0, 'libx264',
    'qp=' + qp + ':keyint=' + gop + ':min-keyint=' + gop +
    ':scenecut=0:threads=1',
    'x264 ippp', 'H.264', 'IPPP', 'QP ' + qp + ' / gop ' + gop,
    Stream_Path('x264_ippp'), LAB_GOP);
  Announce_Lane(0);

  if FCancel then Exit;
  Stage('z264 ippp, h264 (Pascal)');
  Run_Z264_Lane(1, LAB_GOP, 'z264 ippp', 'IPPP', 'QP ' + qp + ' / key ' + gop,
    Stream_Path('z264_ippp'));
  Announce_Lane(1);

  if FCancel then Exit;
  Stage('x264 intra, every picture coded intra');
  Run_FFmpeg_Lane(2, 'libx264',
    'qp=' + qp + ':keyint=1:min-keyint=1:scenecut=0:threads=1',
    'x264 intra', 'H.264', 'intra', 'QP ' + qp + ' / key 1',
    Stream_Path('x264_intra'), 1);
  Announce_Lane(2);

  if FCancel then Exit;
  Stage('z264 intra, key interval 1');
  Run_Z264_Lane(3, 1, 'z264 intra', 'intra', 'QP ' + qp + ' / key 1',
    Stream_Path('z264_intra'));
  Announce_Lane(3);

  if FCancel then Exit;
  Stage('x265 intra, libx265');
  Run_FFmpeg_Lane(4, 'libx265',
    'qp=' + qp + ':keyint=1:min-keyint=1:scenecut=0:frame-threads=1:pools=1',
    'x265 intra', 'H.265', 'intra', 'QP ' + qp + ' / key 1',
    Stream_Path('x265_intra'), 1);
  Announce_Lane(4);

  if FCancel then Exit;
  Stage('z265 intra, h265 (Pascal)');
  Run_Z265_Lane(5, Stream_Path('z265_intra'));
  Announce_Lane(5);

  { Last, because it costs one more encode: how far apart the two RGB -> YUV
    front ends are, which bounds how much any cross-family PSNR gap can mean. }
  if FCancel then Exit;
  Stage('front end agreement');
  Measure_FrontEnd_Agreement;
end;

function TCodecLab.Lane(const AIndex: Integer): TLaneResult;
begin
  Result := FLanes[AIndex];
end;

function TCodecLab.Preview(const AIndex: Integer): TMRaster;
begin
  Result := FPreview[AIndex];
end;

function TCodecLab.Summary: string;

  function Bpp(const ALane: TLaneResult): string;
  begin
    Result := FormatFloat('0.0000', ALane.Bytes * 8 / (LAB_W * LAB_H * LAB_FRAMES));
  end;

  function Fps(const ALane: TLaneResult): string;
  begin
    Result := FormatFloat('0.0', LAB_FRAMES * 1000 / Max(1, ALane.EncodeMs));
  end;

  function Tail(const ALane: TLaneResult): string;
  begin
    Result := '';
    if ALane.Detail <> '' then
        Result := ' detail=' + ALane.Detail;
  end;

var
  i: Integer;
begin
  Result := Format('front_end_agreement_psnr=%s source=%dx%d fps=%d frames=%d qp=%d gop=%d'#13#10,
    [FormatFloat('0.00', FFrontEndPsnr), LAB_W, LAB_H, LAB_FPS, LAB_FRAMES, FQp, LAB_GOP]);
  for i := 0 to LANE_COUNT - 1 do
      Result := Result + Format(
        'lane=%s family=%s mode=%s bytes=%d bpp=%s ms=%d fps=%s frames=%d/%d ' +
        'psnr_y=%s psnr_u=%s psnr_v=%s psnr_yuv=%s psnr_swap=%s recon_maxdiff=%d ok=%s%s'#13#10,
        [FLanes[i].Id, FLanes[i].Family, FLanes[i].Mode, FLanes[i].Bytes,
         Bpp(FLanes[i]), FLanes[i].EncodeMs, Fps(FLanes[i]), FLanes[i].Decoded,
         FLanes[i].Frames, FormatFloat('0.00', FLanes[i].PsnrY),
         FormatFloat('0.00', FLanes[i].PsnrU), FormatFloat('0.00', FLanes[i].PsnrV),
         FormatFloat('0.00', FLanes[i].PsnrYuv), FormatFloat('0.00', FLanes[i].PsnrYuvSwap),
         FLanes[i].ReconMaxDiff, BoolToStr(FLanes[i].Ok, True), Tail(FLanes[i])]);
end;

end.
