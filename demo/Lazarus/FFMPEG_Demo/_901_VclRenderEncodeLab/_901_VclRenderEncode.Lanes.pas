unit _901_VclRenderEncode.Lanes;

{
  VCL RENDER + ENCODE LAB - THE MEASUREMENT ENGINE
  ================================================

  WHAT THIS UNIT DOES
  -------------------
  It produces the source material itself.  A Z.DrawEngine backed by
  TDrawEngineInterface_VCL rasterizes N consecutive frames of an animated scene
  into memory, off screen, without a single window being involved in the
  picture.  Those frames are then handed to five independent encoders, each of
  which writes a real file, and every file is decoded back and compared with the
  source picture it came from.

  THE FIVE LANES
  --------------
    0  x264 ippp    libx264 through Z.FFMPEG.Writer, constant QP, GOP 12
    1  z264 ippp    the pure Pascal encoder h264 (Pascal), TH264_Encoder___, key 12
    2  x265 intra   libx265 through Z.FFMPEG.Writer, every picture an IDR
    3  z265 intra   the pure Pascal encoder h265 (Pascal), TH265Encoder, IDR only
    4  x265 ippp    libx265 with inter prediction, GOP 12, no Pascal counterpart

  WHY THE PAIRS ARE MATCHED THIS WAY
  ----------------------------------
  The Pascal H.265 encoder emits IDR pictures only, so it has no inter-predicted
  mode to put against a GOP 12 H.265 lane.  Each pair is therefore matched in
  picture structure: H.264 IPPP against H.264 IPPP, H.265 all-intra against
  H.265 all-intra.  Reading H.264 against H.265 is still possible on the page,
  but the two standards do not mean the same thing by one QP number.

  Lane 4 exists to answer a question the pair alone cannot: the H.265 all-intra
  gap mixes two effects - a weaker encoder and the absence of inter prediction.
  With libx265 also running IPPP at the same GOP, the difference between lane 2
  and lane 4 is what inter prediction buys inside one encoder, which bounds how
  much of the z265 deficit is the missing feature rather than the implementation.
  It has no Pascal partner because the Pascal side cannot produce a P picture.

  HOW THE PICTURE REACHES THE ENCODER
  -----------------------------------
  Two different front ends are involved and that is deliberate, because they are
  part of each implementation:

    * the FFmpeg lanes are handed the BGRA raster the renderer produced and
      convert to yuv420p inside libswscale;
    * the Pascal lanes are handed a 4:2:0 picture converted once by
      TPlanarImage.LoadFromRaster, and both of them receive bit identical bytes.

  One lossless libx264 pass at QP 0 measures how far those two front ends are
  from each other.  Decoding a lossless stream returns exactly the YUV that
  libswscale produced, so the PSNR of that pass against my planar picture is the
  front end disagreement.  It is reported next to the results, because any
  cross-family PSNR gap smaller than it is not a codec difference.

  HOW PSNR IS TAKEN
  -----------------
  On the decoder's own planes, from TFFMPEG_Reader.Decoded_Frame, before any
  sws_scale to BGRA.  Measuring on the raster would fold a YUV -> RGB -> YUV
  round trip into the number and report it as codec error.

  Plane order is checked rather than assumed: the same accumulation is run with
  U and V exchanged, and that variant has to score worse.  If it ever scored
  better, the bitstream and my planes would be disagreeing about chroma order.

  SELF CHECKS THAT FAIL A LANE
  ----------------------------
    * a decoded frame count that differs from the encoded count
    * a decoder output format other than yuv420p
    * an encoder that cannot open, or produces an empty access unit
    * for the Pascal H.265 lane, its own reconstruction against the decoded
      picture of its own bitstream: it codes IDR with the loop filter off, so
      the two must be identical, and a difference means the bitstream does not
      describe the picture the encoder believes it wrote
}

{ Port note (Lazarus/FPC build of this unit).

  1. The dialect is stated instead of assumed.  Delphi has only one, Lazarus
     compiles ObjFPC by default, and under ObjFPC this unit fails on pointer
     indexing ({$POINTERMATH}) and on locals that shadow fields.
  2. This lab used to rasterise its source frames through
     TDrawEngineInterface_VCL, which hands the pixels out as a VCL TBitmap.
     The port rasterises through TDrawEngine_Raster, which draws straight into
     a TMRaster: the encoders receive exactly the same bytes (the copy out of
     the interface used to be the only step between the renderer and the
     encoder), and the unit no longer depends on a window toolkit at all. }
{$MODE DELPHI}{$H+}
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
  LANE_COUNT = 5;

  { Lane order on the page and in the results: the two matched pairs first, the
    unpaired libx265 inter lane last, because it is evidence about the H.265
    pair rather than a contestant in it. }
  LANE_X264_IPPP = 0;
  LANE_Z264_IPPP = 1;
  LANE_X265_INTRA = 2;
  LANE_Z265_INTRA = 3;
  LANE_X265_IPPP = 4;

  { Defaults.  480 x 272 keeps a 16:9 shape while staying a multiple of 16 in
    both axes, which h265 (Pascal) requires; the caller can override
    every one of these, and the lab fails a lane loudly rather than producing a
    bitstream when a size the codec cannot take is asked for. }
  DEF_W = 480;
  DEF_H = 272;
  DEF_FPS = 24;
  DEF_FRAMES = 48;

  { One QP for every lane.  Not a quality claim: it is the knob that makes byte
    counts comparable at all, because every encoder then faces the same
    quantiser step. }
  DEF_QP = 26;
  DEF_GOP = 12;

type
  { Progress notice for an interactive host.  A plain "of object" method type
    rather than an anonymous one, so the window can bind a worker's method to it
    across units without the two sides having to share an anonymous type. }
  TLabStageNotice = procedure(const AText: string) of object;

  { The two Pascal picture types come from two units, mean two different things
    and have two different lifetimes: the H.264 one is a TCore_Object and is
    released with DisposeObject, the H.265 one is a plain class and is released
    with Free. }
  T264Picture = Z.h264.Image_LIB.TPlanarImage;
  T265Picture = Z.h265.Types.TPlanarImage;

  TLaneResult = record
    Id: string;
    Family: string;
    Encoder: string;
    Mode: string;
    Knob: string;
    { The lane this one is compared against on the page, or -1 when it stands
      alone.  Stored with the result so the page never has to guess. }
    Pair: Integer;
    Bytes: Int64;
    EncodeMs: Int64;
    DecodeMs: Int64;
    Frames: Integer;
    Decoded: Integer;
    PsnrY: Double;
    PsnrU: Double;
    PsnrV: Double;
    PsnrYuv: Double;
    { The same measurement with U and V exchanged.  A correct pairing lands
      slightly below PsnrYuv; a positive gap would mean swapped planes. }
    PsnrYuvSwap: Double;
    { Largest |recon - decoded| on luma over all frames: -1 not measured, 0
      means the bitstream reproduces the encoder's own reconstruction. }
    ReconMaxDiff: Integer;
    Ok: Boolean;
    Detail: string;
  end;

  { One QP of a rate-distortion sweep: the same five lanes, rerun at another
    quantiser, with the picture rendered once and reused. }
  TSweepRow = record
    Qp: Integer;
    Lanes: array [0 .. LANE_COUNT - 1] of TLaneResult;
  end;

  TRenderEncodeLab = class
  private
    FWorkDir: string;
    { Name of the executable this lab belongs to, computed once: every stream it
      writes starts with it, so two demos in one folder cannot collide. }
    FExePrefix: string;
    FPrefix: string;
    FW: Integer;
    FH: Integer;
    FFps: Integer;
    FFrames: Integer;
    FQp: Integer;
    FGop: Integer;
    FSrc: array of TMRaster;
    FSrcYuv: array of T264Picture;
    FSrcYuv265: array of T265Picture;
    F265Recon: array of T265Picture;
    FPreview: array [0 .. LANE_COUNT - 1] of TMRaster;
    FLanes: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FFrontEndPsnr: Double;
    FRenderMs: Int64;
    FRendered: Boolean;
    FFanned: Boolean;
    FRan: Boolean;
    FOn_Stage: TLabStageNotice;
    FCancelled: Boolean;
    procedure Stage(const AText: string);

    procedure Build_Buffers;
    procedure Render_Frame(Eng: TDrawEngine; const AIndex: Integer);
    procedure Init_Lane(const AIndex: Integer; const AId, AFamily, AMode,
      AKnob: string; const APair: Integer);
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
      AId, AFamily, AMode, AKnob, APath: string; const AGop, APair: Integer);
    procedure Run_Z264_Lane(const ALane: Integer; const AGop: Integer;
      const AId, AMode, AKnob, APath: string; const APair: Integer);
    procedure Run_Z265_Lane(const ALane: Integer; const APath: string;
      const APair: Integer);
  public
    constructor Create(const AWorkDir: string; const AW, AH, AFps, AFrames,
      AQp, AGop: Integer);
    destructor Destroy; override;

    { Rasters the frames into memory.  Called once by Run, and separately by a
      sweep so the picture is drawn exactly once for every QP. }
    procedure Render;
    { Encodes every lane at the current QP, decodes every file back, scores it.
      Safe to call once per QP; previews are replaced on each call. }
    procedure Run_Lanes;
    { Render if needed, then one full pass at the current QP. }
    procedure Run;
    procedure Set_Qp(const AValue: Integer);
    { Elementary streams go to the work directory; a sweep gives each QP its own
      subdirectory through this prefix, so a sweep does not overwrite the files
      the main page describes. }
    procedure Set_Stream_Prefix(const AValue: string);

    { Interactive hosts drive the same lab from a worker thread.  On_Stage says
      which lane is about to be encoded, so a window can show progress instead
      of a frozen frame; Request_Cancel is honoured between lanes, which bounds
      the wait to one encode rather than to the whole sweep. }
    procedure Request_Cancel;
    property On_Stage: TLabStageNotice read FOn_Stage write FOn_Stage;
    property Cancelled: Boolean read FCancelled;

    function Lane(const AIndex: Integer): TLaneResult;
    function Preview(const AIndex: Integer): TMRaster;
    function Summary: string;
    function Qp_Label: string;

    property WorkDir: string read FWorkDir;
    property W: Integer read FW;
    property H: Integer read FH;
    property Fps: Integer read FFps;
    property Frames: Integer read FFrames;
    property Qp: Integer read FQp;
    property Gop: Integer read FGop;
    property Ran: Boolean read FRan;
    { Wall clock of rasterizing all frames into memory, before any encoding. }
    property RenderMs: Int64 read FRenderMs;
    { Agreement between FFmpeg's RGB -> yuv420p front end and the Pascal one,
      as PSNR over the same frames. Read it before reading any cross-family
      PSNR gap. }
    property FrontEndPsnr: Double read FFrontEndPsnr;
  end;

{ Rasterizes one frame of the animated scene at the given geometry.
  Deterministic: the same call produces the same pixels on every run, which is
  what makes the byte counts reproducible. }
procedure Draw_Lab_Frame(Eng: TDrawEngine; const AIndex, AW, AH, AFrames,
  AFps: Integer);

function Now_MS: Int64;

implementation

function Now_MS: Int64;
begin
  Result := Trunc(Now * 86400000);
end;

function C(r, g, b, a: Single): TDEColor;
begin
  Result := DEColor(r, g, b, a);
end;

{ A hash, not a random number: the texture patch below has to be identical on
  every run or the byte counts stop being reproducible. }
function Hash8(x, y: Integer): Integer;
begin
  Result := ((x * 73856093) xor (y * 19349663)) and $FF;
end;

procedure Draw_Lab_Frame(Eng: TDrawEngine; const AIndex, AW, AH, AFrames,
  AFps: Integer);
var
  i, x, y, bx, by, v: Integer;
  t, ang: Single;
begin
  t := AIndex / AFps;
  Eng.ViewOptions := [];

  { Background: a vertical ramp drawn as flat bands, cheap to render and easy
    for an intra coder to predict vertically. }
  i := 0;
  y := 0;
  while y < AH do
    begin
      v := 18 + (i * 3);
      Eng.FillBox(RectV2(0, y, AW, y + 8), C(v / 255, (v + 4) / 255, (v + 10) / 255, 1));
      Inc(i);
      y := y + 8;
    end;

  { A static grid: nothing changes there between frames, so a P picture should
    spend almost nothing on it and an all-intra pass should pay for it. }
  x := 0;
  while x < AW do
    begin
      Eng.DrawLine(Vec2(x, 0), Vec2(x, AH), C(0.16, 0.22, 0.30, 1), 1);
      x := x + 40;
    end;
  y := 0;
  while y < AH do
    begin
      Eng.DrawLine(Vec2(0, y), Vec2(AW, y), C(0.16, 0.22, 0.30, 1), 1);
      y := y + 34;
    end;

  { A deterministic noise patch: 160 x 72 at the top left.  Without something
    high frequency in the picture every encoder would only see flat areas and
    the quantiser setting would barely show in the byte count. }
  for by := 0 to 8 do
    for bx := 0 to 19 do
      begin
        v := Hash8(bx, by + AIndex div 12);
        Eng.FillBox(RectV2(20 + bx * 8, 20 + by * 8, 28 + bx * 8, 28 + by * 8),
          C(v / 255, (v * 5 div 7) / 255, (v * 3 div 5) / 255, 1));
      end;

  { Motion 1: a disc crossing diagonally, seven pixels a frame. }
  bx := 40 + ((AIndex * 7) mod Max(1, AW - 120));
  by := 150 + Round(30 * Sin(t * 3.4));
  Eng.FillEllipse(RectV2(bx, by, bx + 82, by + 82), C(0.20, 0.78, 0.90, 1));

  { Motion 2: a solid rectangle going the other way. }
  bx := AW - 100 - ((AIndex * 11) mod Max(1, AW - 160));
  Eng.FillBox(RectV2(bx, 96, bx + 72, 150), C(1.0, 0.70, 0.22, 1));

  { Motion 3: a thin bar rotating about the frame centre, which produces a long
    diagonal edge that an inter coder has to actually predict. }
  ang := AIndex * 6.0;
  Eng.DrawLine(Vec2(AW * 0.5, AH * 0.62),
    Vec2(AW * 0.5 + 150 * Cos(ang * Pi / 180), AH * 0.62 + 150 * Sin(ang * Pi / 180)),
    C(0.95, 0.36, 0.42, 1), 5);

  { Inside the last 34 rows only, so a small frame height cannot make the label
    cover the moving content. }
  if AH > 60 then
      Eng.DrawText(Format('FRAME %2.2d / %2.2d', [AIndex, AFrames]), 15,
        RectV2(20, AH - 34, AW - 20, AH - 8), C(0.93, 0.95, 1.0, 1), False);
  Eng.Flush;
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

constructor TRenderEncodeLab.Create(const AWorkDir: string; const AW, AH, AFps,
  AFrames, AQp, AGop: Integer);
var
  i: Integer;
begin
  inherited Create;
  FWorkDir := IncludeTrailingPathDelimiter(AWorkDir);
  ForceDirectories(FWorkDir);
  { The exe's own name owns every stream file this lab writes. }
  FExePrefix := ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_';
  { Even dimensions are a 4:2:0 requirement; anything smaller than 64 would make
    the scene's own elements overlap each other.  Both are rejected here rather
    than producing a bitstream nobody asked for. }
  if (AW < 64) or (AH < 64) or Odd(AW) or Odd(AH) then
      raise Exception.CreateFmt('picture must be at least 64x64 and even, got %dx%d',
      [AW, AH]);
  FW := AW;
  FH := AH;
  FFps := Max(1, AFps);
  FFrames := Max(2, AFrames);
  FQp := Max(0, AQp);
  FGop := Max(1, AGop);

  FFanned := False;
  FRendered := False;
  FRan := False;
  FRenderMs := 0;
  FFrontEndPsnr := 0;
  FPrefix := '';
  for i := 0 to LANE_COUNT - 1 do
    begin
      FPreview[i] := TMRaster.Create;
      FPreview[i].SetSize(FW, FH);
      Init_Lane(i, '', '', '', '', -1);
    end;
  Build_Buffers;
end;

destructor TRenderEncodeLab.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(FSrc) do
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

{ Allocates the source arrays for the current geometry.  Called once per lab;
  a sweep reuses the same arrays for every QP, which is why the picture is
  rendered once and every QP is measured on identical pixels. }
procedure TRenderEncodeLab.Build_Buffers;
var
  i: Integer;
begin
  for i := 0 to High(FSrc) do
    begin
      DisposeObject(FSrc[i]);
      DisposeObject(FSrcYuv[i]);
      if FSrcYuv265[i] <> nil then
          FSrcYuv265[i].Free;
      if F265Recon[i] <> nil then
          F265Recon[i].Free;
    end;
  SetLength(FSrc, FFrames);
  SetLength(FSrcYuv, FFrames);
  SetLength(FSrcYuv265, FFrames);
  SetLength(F265Recon, FFrames);
  for i := 0 to FFrames - 1 do
    begin
      FSrc[i] := TMRaster.Create;
      FSrc[i].SetSize(FW, FH);
      FSrcYuv[i] := T264Picture.Create(FW, FH);
      FSrcYuv265[i] := T265Picture.Create(FW, FH);
      F265Recon[i] := nil;
    end;
  FRendered := False;
  FRan := False;
end;

procedure TRenderEncodeLab.Set_Qp(const AValue: Integer);
begin
  FQp := Max(0, AValue);
end;

procedure TRenderEncodeLab.Set_Stream_Prefix(const AValue: string);
begin
  { A flat name component, never a folder: every file this demo writes has to
    land in the executable's own directory. }
  FPrefix := AValue;
end;

{ A record with managed fields must be initialised field by field: FillChar
  would wipe the string reference counts and leak the old values. }
procedure TRenderEncodeLab.Init_Lane(const AIndex: Integer; const AId, AFamily,
  AMode, AKnob: string; const APair: Integer);
begin
  FLanes[AIndex].Id := AId;
  FLanes[AIndex].Family := AFamily;
  FLanes[AIndex].Encoder := '';
  FLanes[AIndex].Mode := AMode;
  FLanes[AIndex].Knob := AKnob;
  FLanes[AIndex].Pair := APair;
  FLanes[AIndex].Bytes := 0;
  FLanes[AIndex].EncodeMs := 0;
  FLanes[AIndex].DecodeMs := 0;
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

{ The only place in the program that touches the renderer for the encode
  source.  Every lane downstream sees the same bytes, so a difference in the
  results cannot come from the picture. }
procedure TRenderEncodeLab.Render;
var
  i, x, y: Integer;
  Intf: TDrawEngine_Raster;
  Eng: TDrawEngine;
  src: T264Picture;
  p: T265Picture;
  q: PByteArray;
  t0: Int64;
begin
  if FRendered then
      Exit;
  Intf := TDrawEngine_Raster.Create;
  Eng := TDrawEngine.Create;
  try
      Eng.DrawInterface := Intf;
      t0 := Now_MS;
      for i := 0 to FFrames - 1 do
        begin
          { Each frame gets its own raster bound to the interface, so the pixels
            the encoder reads are the pixels the renderer wrote - no copy sits
            between them any more.  SetWorkMemory also sizes the engine to the
            raster.  The clear colour is explicit because a frame is only
            guaranteed to repaint every pixel, and a rerun of the same lab must
            not be able to inherit a previous frame's edge. }
          FSrc[i].SetSize(FW, FH, RColor(0, 0, 0));
          Intf.SetWorkMemory(FSrc[i]);
          Eng.SetSize;
          Render_Frame(Eng, i);
          { One conversion to 4:2:0, shared by both Pascal lanes. The library
            writes U to plane[1] and V to plane[2] with the BT.601 limited
            range tables, which is also what an AVFrame holds. }
          src := FSrcYuv[i];
          src.LoadFromRaster(FSrc[i]);

          { The H.265 encoder has its own picture type with its own strides, so
            the planes are copied across instead of converted a second time -
            copying guarantees both Pascal lanes see bit identical input. }
          p := FSrcYuv265[i];
          q := PByteArray(p.Y.Data);
          for y := 0 to FH - 1 do
            for x := 0 to FW - 1 do
                q[y * p.Y.Stride + x] := src.plane[0][y * src.stride + x];
          q := PByteArray(p.U.Data);
          for y := 0 to (FH div 2) - 1 do
            for x := 0 to (FW div 2) - 1 do
                q[y * p.U.Stride + x] := src.plane[1][y * src.stride_c + x];
          q := PByteArray(p.V.Data);
          for y := 0 to (FH div 2) - 1 do
            for x := 0 to (FW div 2) - 1 do
                q[y * p.V.Stride + x] := src.plane[2][y * src.stride_c + x];
        end;
      FRenderMs := Now_MS - t0;
      FRendered := True;
  finally
      Eng.Free;
      Intf.Free;
  end;
end;

procedure TRenderEncodeLab.Render_Frame(Eng: TDrawEngine; const AIndex: Integer);
begin
  Draw_Lab_Frame(Eng, AIndex, FW, FH, FFrames, FFps);
end;

function TRenderEncodeLab.Stream_Path(const AId: string): string;
begin
  { <exe>_<sweep prefix><lane>.es beside the executable: one flat folder, every
    name unique to this executable and this lane. }
  Result := FWorkDir + FExePrefix + FPrefix + AId + '.es';
end;

{ --- libx264 / libx265 through Z.FFMPEG.Writer --------------------------- }

function TRenderEncodeLab.Encode_FFmpeg(const ACodec, AParams: string;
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
      if not w.OpenCodec(ACodec, FW, FH, FFps, AGop, 0, 1000000) then
        begin
          ADetail := 'open failed';
          Exit;
        end;
      ADetail := w.GPU_Encoder_Name;
      t0 := Now_MS;
      for i := 0 to FFrames - 1 do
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

function TRenderEncodeLab.Encode_Z264(const AGop: Integer; const APath: string;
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
  Param := TEncodingParameters.Create(FW, FH, FFps);
  ms := TMS64.CustomCreate(1 shl 20);
  Enc := nil;
  buf := nil;
  try
      Param.SetStreamParams(FW, FH, FFrames, FFps);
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
      buf := GetMemory(FW * FH * 8);
      t0 := Now_MS;
      for i := 0 to FFrames - 1 do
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

function TRenderEncodeLab.Encode_Z265(const APath: string; out AMs: Int64;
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
  if (FW mod 16 <> 0) or (FH mod 16 <> 0) then
    begin
      ADetail := Format('picture %dx%d is not a multiple of 16, which this encoder requires',
        [FW, FH]);
      Exit;
    end;
  ms := TMS64.CustomCreate(1 shl 20);
  Enc := TH265Encoder.Create(FW, FH, FQp);
  try
      t0 := Now_MS;
      for i := 0 to FFrames - 1 do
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
              F265Recon[i] := T265Picture.Create(FW, FH);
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

procedure TRenderEncodeLab.Decode_Measure(const APath: string;
  var ALane: TLaneResult; const APreview: TMRaster; const AUseRecon: Boolean);
var
  rd: TFFMPEG_Reader;
  r: TMRaster;
  f: PAVFrame;
  src: T264Picture;
  sum_y, sum_u, sum_v, sum_us, sum_vs: Double;
  cnt_y, cnt_c: Int64;
  n, maxd, d: Integer;
  t0: Int64;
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
      t0 := Now_MS;
      while rd.ReadFrame(r, False) do
        begin
          f := rd.Decoded_Frame;
          if f = nil then
            begin
              ALane.Detail := ALane.Detail + ' no decoded frame';
              Break;
            end;
          if n >= FFrames then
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
            FW, FH, sum_y);
          Acc_Plane(src.plane[1], src.stride_c, f^.data[1], f^.linesize[1],
            FW div 2, FH div 2, sum_u);
          Acc_Plane(src.plane[2], src.stride_c, f^.data[2], f^.linesize[2],
            FW div 2, FH div 2, sum_v);
          { The swapped pairing: used only to prove the plane order is right. }
          Acc_Plane(src.plane[2], src.stride_c, f^.data[1], f^.linesize[1],
            FW div 2, FH div 2, sum_us);
          Acc_Plane(src.plane[1], src.stride_c, f^.data[2], f^.linesize[2],
            FW div 2, FH div 2, sum_vs);
          Inc(cnt_y, FW * FH);
          Inc(cnt_c, (FW div 2) * (FH div 2));

          if AUseRecon and (F265Recon[n] <> nil) then
            begin
              d := Max_Abs_Diff(PByte(F265Recon[n].Y.Data), F265Recon[n].Y.Stride,
                f^.data[0], f^.linesize[0], FW, FH);
              if d > maxd then
                  maxd := d;
            end;

          if (APreview <> nil) and (n = Min(40, FFrames - 1)) then
              APreview.Assign(r);

          Inc(n);
        end;
      ALane.DecodeMs := Now_MS - t0;

      ALane.Decoded := n;
      ALane.PsnrY := Psnr_Of(sum_y, cnt_y);
      ALane.PsnrU := Psnr_Of(sum_u, cnt_c);
      ALane.PsnrV := Psnr_Of(sum_v, cnt_c);
      { 4:1:1 weighting of the plane MSEs, the shape the rate-distortion tables
        use for 4:2:0. }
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

{ The FFmpeg lanes are fed BGRA and convert inside the writer; the Pascal lanes
  are fed a 4:2:0 picture converted here.  The two front ends are different
  code, so every lane measured against my planes carries that difference as if
  it were codec error.  One lossless pass quantifies it: x264 at QP 0 returns
  its own input, so decoding that stream yields exactly the YUV the writer's
  front end produced. }
procedure TRenderEncodeLab.Measure_FrontEnd_Agreement;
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
  probe.Pair := -1;
  probe.Bytes := 0;
  probe.EncodeMs := 0;
  probe.DecodeMs := 0;
  probe.Frames := FFrames;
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

procedure TRenderEncodeLab.Run_FFmpeg_Lane(const ALane: Integer; const ACodec,
  AParams, AId, AFamily, AMode, AKnob, APath: string; const AGop,
  APair: Integer);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, AId, AFamily, AMode, AKnob, APair);
  FLanes[ALane].Encoder := ACodec;
  FLanes[ALane].Frames := FFrames;
  b := Encode_FFmpeg(ACodec, AParams, AGop, APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], False);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = FFrames) and
    (FLanes[ALane].Detail = '');
end;

procedure TRenderEncodeLab.Run_Z264_Lane(const ALane: Integer; const AGop: Integer;
  const AId, AMode, AKnob, APath: string; const APair: Integer);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, AId, 'H.264', AMode, AKnob, APair);
  FLanes[ALane].Encoder := 'Pascal';
  FLanes[ALane].Frames := FFrames;
  b := Encode_Z264(AGop, APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], False);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = FFrames) and
    (FLanes[ALane].Detail = '');
end;

procedure TRenderEncodeLab.Run_Z265_Lane(const ALane: Integer; const APath: string;
  const APair: Integer);
var
  detail: string;
  b: Int64;
begin
  Init_Lane(ALane, 'z265 intra', 'H.265', 'intra', 'QP ' + IntToStr(FQp), APair);
  FLanes[ALane].Encoder := 'Pascal';
  FLanes[ALane].Frames := FFrames;
  b := Encode_Z265(APath, FLanes[ALane].EncodeMs, detail);
  if b <= 0 then
    begin
      FLanes[ALane].Detail := detail;
      Exit;
    end;
  FLanes[ALane].Bytes := b;
  Decode_Measure(APath, FLanes[ALane], FPreview[ALane], True);
  FLanes[ALane].Ok := (FLanes[ALane].Decoded = FFrames) and
    (FLanes[ALane].Detail = '');
end;

procedure TRenderEncodeLab.Request_Cancel;
begin
  FCancelled := True;
end;

procedure TRenderEncodeLab.Stage(const AText: string);
begin
  if Assigned(FOn_Stage) then
      FOn_Stage(AText);
end;

procedure TRenderEncodeLab.Run_Lanes;
var
  qp: string;
  gop: string;
begin
  Render;
  if FCancelled then
      Exit;
  qp := IntToStr(FQp);
  gop := IntToStr(FGop);

  { libx264 and libx265 do not share option spellings. Both take rate control
    through their own params dictionary; for libx265 that is the only route
    that works here, because the writer always sets ctx.bit_rate and libx265
    then picks ABR, where a standalone "qp" AVOption is ignored. That was
    measured with probe_enc_options, not assumed.

    bframes=0 is stated rather than inherited: the default for libx265 is four
    B frames, which would make the lane an IBBP structure and the IPPP label on
    the page a lie.  tools\run.ps1 re-reads the picture types out of the file
    with ffprobe, so the label is checked by something outside this program. }
  Stage('x264 ippp');
  if FCancelled then
      Exit;
  Run_FFmpeg_Lane(LANE_X264_IPPP, 'libx264',
    'qp=' + qp + ':keyint=' + gop + ':min-keyint=' + gop + ':scenecut=0:threads=1',
    'x264 ippp', 'H.264', 'IPPP', 'QP ' + qp + ' / gop ' + gop,
    Stream_Path('x264_ippp'), FGop, LANE_Z264_IPPP);

  Stage('z264 ippp');
  if FCancelled then
      Exit;
  Run_Z264_Lane(LANE_Z264_IPPP, FGop, 'z264 ippp', 'IPPP',
    'QP ' + qp + ' / key ' + gop, Stream_Path('z264_ippp'), LANE_X264_IPPP);

  Stage('x265 intra');
  if FCancelled then
      Exit;
  Run_FFmpeg_Lane(LANE_X265_INTRA, 'libx265',
    'qp=' + qp + ':keyint=1:min-keyint=1:scenecut=0:frame-threads=1:pools=1:bframes=0',
    'x265 intra', 'H.265', 'intra', 'QP ' + qp + ' / key 1',
    Stream_Path('x265_intra'), 1, LANE_Z265_INTRA);

  Stage('z265 intra');
  if FCancelled then
      Exit;
  Run_Z265_Lane(LANE_Z265_INTRA, Stream_Path('z265_intra'), LANE_X265_INTRA);

  { The unpaired lane: what libx265 does with inter prediction, so the intra
    gap can be split into "weaker encoder" and "no P pictures at all". }
  Stage('x265 ippp');
  if FCancelled then
      Exit;
  Run_FFmpeg_Lane(LANE_X265_IPPP, 'libx265',
    'qp=' + qp + ':keyint=' + gop + ':min-keyint=' + gop + ':scenecut=0:' +
    'frame-threads=1:pools=1:bframes=0',
    'x265 ippp', 'H.265', 'IPPP', 'QP ' + qp + ' / gop ' + gop,
    Stream_Path('x265_ippp'), FGop, LANE_X265_INTRA);

  if not FFanned then
    begin
      FFanned := True;
      { Last, because it costs one more encode: how far apart the two RGB -> YUV
        front ends are, which bounds how much any cross-family PSNR gap can mean.
        QP independent, so a sweep pays for it once. }
      Measure_FrontEnd_Agreement;
    end;
  FRan := True;
end;

procedure TRenderEncodeLab.Run;
begin
  Render;
  Run_Lanes;
end;

function TRenderEncodeLab.Lane(const AIndex: Integer): TLaneResult;
begin
  Result := FLanes[AIndex];
end;

function TRenderEncodeLab.Preview(const AIndex: Integer): TMRaster;
begin
  Result := FPreview[AIndex];
end;

function TRenderEncodeLab.Qp_Label: string;
begin
  Result := 'QP ' + IntToStr(FQp);
end;

function TRenderEncodeLab.Summary: string;

  function Kb(const ABytes: Int64): string;
  begin
    Result := FormatFloat('0.0', ABytes / 1024);
  end;

  function Tail(const ALane: TLaneResult): string;
  begin
    if ALane.Ok then
        Result := 'ok'
    else if ALane.Detail <> '' then
        Result := ALane.Detail
    else
        Result := 'failed';
  end;

var
  i: Integer;
begin
  Result := '';
  Result := Result + Format('render %d frames %dx%d in %d ms (%.1f fps)%s',
    [FFrames, FW, FH, FRenderMs,
     FFrames * 1000 / Max(1, FRenderMs), sLineBreak]);
  for i := 0 to LANE_COUNT - 1 do
      Result := Result + Format('%-11s %-6s %8s KB  enc %5d ms  dec %4d ms  %.2f dB  [%s]%s',
        [FLanes[i].Id, FLanes[i].Family, Kb(FLanes[i].Bytes), FLanes[i].EncodeMs,
         FLanes[i].DecodeMs, FLanes[i].PsnrYuv, Tail(FLanes[i]), sLineBreak]);
  Result := Result + Format('front end agreement %.2f dB%s',
    [FFrontEndPsnr, sLineBreak]);
end;

end.
