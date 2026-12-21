unit Z.FFMPEG.Writer;

{ ****************************************************************************** }
{ * FFmpeg 9.0.2 video encoder                                                 * }
{ ****************************************************************************** }
(*
 * Port of the 4.0 based encoder wrapper to FFmpeg 9.0.2.
 *
 * The public surface is deliberately identical to the old unit, because callers
 * (Z.FFMPEG.Reader and the zAI wrappers) must keep compiling unchanged. What
 * changed is the internals, and every change below fixes a defect of the old
 * code, not a matter of taste:
 *
 *  1. av_codec_next() was removed in 5.0; the decoder list is enumerated with
 *     av_codec_iterate() and an opaque iterator.
 *  2. The frame was written by sws_scale() *before* av_frame_make_writable().
 *     Once the encoder holds a reference to the previous buffer this writes
 *     into memory the encoder may still read; the make_writable() call must
 *     come first.
 *  3. The scaler was created once, for the size given at open time, and any
 *     raster of another size was silently resized in place with
 *     TMRaster.Zoom(), i.e. the *caller's* raster was modified. The scaler is
 *     now rebuilt on demand with sws_getCachedContext(), which also handles a
 *     change of source size between frames. Nothing is modified outside this
 *     object any more.
 *  4. Width and Height were rounded down to even numbers for the codec context
 *     but the scaler and the "last size" bookkeeping used the unrounded
 *     values, so odd input produced a stride that did not match the raster.
 *     Rounded and used values are now one and the same, and LastWidth /
 *     LastHeight report them.
 *  5. The pixel format was taken blindly. In 9.0 pix_fmts is no longer part of
 *     AVCodec; the supported list must be queried with
 *     avcodec_get_supported_config(). A format the encoder cannot take used to
 *     make avcodec_open2() fail with a cryptic error; it is now substituted
 *     (and logged) before the open call.
 *  6. Options were handed to avcodec_open2() as an AVDictionary that nobody
 *     released, and a misspelled option only produced a generic open failure.
 *     Options are now applied one by one with av_opt_set() and
 *     AV_OPT_SEARCH_CHILDREN, so a wrong name is reported together with the
 *     codec that rejected it.
 *  7. Fast_Encode_As_MJPEG() reported True even when the codec could not be
 *     opened or the raster could not be encoded.
 *  8. A failed open left the context allocated; CloseCodec() is now the only
 *     place that frees, and every failure path calls it, so the object never
 *     holds a half-open codec.
 *
 * Concurrency: the object is not thread safe as a whole, but all codec work is
 * serialised through Critical, and LockOutput()/UnLockOutoput() give a caller
 * exclusive access to the output stream.
 *
 * Licence: LGPL 2.1 or later, like the rest of the binding.
 *)

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses SysUtils,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.UnicodeMixedLib, Z.ListEngine, Z.MemoryStream, Z.Status,
  Z.MemoryRaster, Z.FFMPEG, Z.FFMPEG.GPU;

const
  { Legacy constants: the names a caller used to have to pass by hand. Kept
    because published code refers to them; the automatic path does not use
    them any more (see GPU below). }
  h264_gpu_encoder = 'h264_nvenc'; // nvidia: h264_nvenc, intel: h264_qsv, amd: h264_amf
  h265_gpu_encoder = 'hevc_nvenc'; // nvidia: hevc_nvenc, intel: hevc_qsv, amd: hevc_amf

type
  TFFMPEG_Writer = class(TCore_Object_Intermediate)
  protected
    FAddional_Options: THashStringList;
    VideoCodec: PAVCodec;
    VideoCodecCtx: PAVCodecContext;
    AVPacket_Ptr: PAVPacket;
    { Frame is the encoder input (native pixel format, buffers owned by libav).
      FrameRGB is only a descriptor: its data[0] / linesize[0] are pointed at
      the caller's raster right before sws_scale(), no pixel buffer is
      allocated for it. }
    Frame, FrameRGB: PAVFrame;
    SWS_CTX: PSwsContext;
    FOutput: TCore_Stream;
    FAutoFreeOutput: Boolean;
    FPixelFormat: TAVPixelFormat;
    { Encoder geometry after the even-number rounding; Frame and the codec
      context always use these values. }
    FLastWidth, FLastHeight: Integer;
    { Presentation timestamp of the next frame. Kept here instead of being
      stored in Frame^.pts, so a failed encode does not consume a timestamp. }
    FFrameIndex: Int64;
    FEncodeNum: Integer;
    { --- GPU switch -------------------------------------------------------
      One request flag (GPU), three observations (GPU_Active,
      GPU_Encoder_Name, GPU_Device_Type). The heavy lifting - which vendors
      exist on this machine and in which order to try them - lives in
      Z.FFMPEG.GPU; the writer only opens candidates until one stays open. }
    FGPU_Requested: Boolean;
    FGPU_Active: Boolean;
    FGPU_Encoder_Name: string;
    FGPU_Device_Type: Integer;
    { Hardware path only: the device, the frame pool on it, the system memory
      frame sws_scale() writes into, and the device frame it is uploaded to. }
    FDevice_Ref: PAVBufferRef;
    FHW_Frames_Ref: PAVBufferRef;
    FGPU_Frame: PAVFrame;
    FGPU_SW_Fmt: TAVPixelFormat;
    { Everything OpenCodec was asked for, so a hardware path that survives
      avcodec_open2() but fails on the first picture can be redone in software
      with exactly the same parameters. }
    FReq_Codec_ID: TAVCodecID;
    FReq_Width, FReq_Height, FReq_PSF, FReq_Gop, FReq_BFrame,
      FReq_QMin, FReq_QMax: Integer;
    FReq_Bitrate: Int64;
    { Output position and size right after the codec opened. Nothing has been
      written at that point, so a late failure can roll the stream back. }
    FOpen_Pos, FOpen_Size: Int64;
    FDegrading: Boolean;
    { Test-only injection: pretends a hardware encoder is open and makes the
      first picture submission fail, which is the one hardware fault a machine
      without a GPU cannot produce by itself. Both flags are off by default and
      exist so the fallback can be proven, not assumed. }
    FTest_Fake_Active: Boolean;
    FTest_Drop_First: Boolean;
    FTest_Had_Fake: Boolean;
    function Is_GPU_Encoder_Name(const AName: string; const ACodec_ID: TAVCodecID): Boolean;
    function OpenCodec_GPU(const ACodec_ID: TAVCodecID; const Width, Height, PSF, gop,
      bFrame, quantizerMin, quantizerMax: Integer; const Bitrate: Int64): Boolean;
    function Prepare_HW_Frames(const AWidth, AHeight: Integer): Boolean;
    { Closes the hardware encoder and reopens the software one with the same
      parameters, after rolling the output stream back to where the codec
      opened. Returns True when the software encoder is usable. }
    function Degrade_To_Software: Boolean;
    procedure ApplyOption(Sender: THashStringList; Name_: PSystemString; const V: SystemString);
    function ChoosePixelFormat(const codec: PAVCodec; const Want: TAVPixelFormat): TAVPixelFormat;
    function EnsureScaler(const SrcWidth, SrcHeight: Integer): Boolean;
    procedure WritePendingPackets;
    function InternalOpenCodec_(const codec: PAVCodec; const Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax: Integer; const Bitrate: Int64): Boolean;
    function EncodeRaster_Locked(raster: TMRaster; var Updated: Integer): Boolean;
    function InternalOpenCodec(const codec: PAVCodec; const Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax: Integer; const Bitrate: Int64): Boolean;
  public
    Critical: TCritical;
    constructor Create(output_: TCore_Stream);
    destructor Destroy; override;

    class procedure PrintEncodec();

    property Addional_Options: THashStringList read FAddional_Options;
    { The single switch. Set it before OpenCodec/OpenH264Codec: every hardware
      encoder the current platform offers is tried in the order
      Z.FFMPEG.GPU considers most likely to work (NVENC, AMF, QSV, VA-API,
      D3D12VA, Vulkan, VideoToolbox, MediaCodec, V4L2-M2M ...). The first one
      whose avcodec_open2() succeeds is used; when none does, the software
      encoder is opened instead and nothing else changes for the caller.
      A codec name passed explicitly to OpenCodec() still wins over the
      automatic list, so existing code keeps its exact behaviour. }
    property GPU: Boolean read FGPU_Requested write FGPU_Requested;
    { True when a hardware encoder really ended up open. }
    property GPU_Active: Boolean read FGPU_Active;
    { Name of the encoder in use, hardware or software. }
    property GPU_Encoder_Name: string read FGPU_Encoder_Name;
    { AVHWDeviceType behind the hardware encoder, GPU_No_Device for software. }
    property GPU_Device_Type: Integer read FGPU_Device_Type;
    { Test hook, not part of the normal API. AFake_Active makes the writer
      behave as if a hardware encoder had opened after the software one did;
      ADrop_First makes the first picture submission fail. Together they drive
      the mid-stream fallback on any machine, including one without a GPU.
      Set them before the first EncodeRaster call. }
    procedure Set_Tolerance_Fault(const AFake_Active, ADrop_First: Boolean);
    { Opent the encoder. PSF <= 0 is replaced by 25. The pixel format is taken
      from PixelFormat; if the encoder does not accept it, the closest format
      it does accept is used and reported through DoStatus. }
    function OpenCodec(const codec_name: U_String; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean; overload;
    function OpenCodec(const codec_id: TAVCodecID; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean; overload;
    function OpenH264Codec(const Width, Height, PSF: Integer; const Bitrate: Int64): Boolean; overload;
    function OpenH264Codec(const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean; overload;
    function OpenH264Codec(const codec_name: U_String; const Width, Height, PSF: Integer; const Bitrate: Int64): Boolean; overload;
    function OpenH264Codec(const codec_name: U_String; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean; overload;
    { MJPEG always encodes full range YUV, so the pixel format is forced to
      YUVJ420P here; the default quantizer range is 2..31. }
    function OpenJPEGCodec(const Width, Height, quantizerMin, quantizerMax: Integer): Boolean; overload;
    function OpenJPEGCodec(const Width, Height: Integer): Boolean; overload;
    procedure CloseCodec;

    function EncodeRaster(raster: TMRaster; var Updated: Integer): Boolean; overload;
    function EncodeRaster(raster: TMRaster): Boolean; overload;
    procedure Flush;

    property EncodeNum: Integer read FEncodeNum;
    function Size: Int64;
    function LockOutput: TCore_Stream;
    procedure UnLockOutoput;
    property AutoFreeOutput: Boolean read FAutoFreeOutput write FAutoFreeOutput;
    { Requested format before open, effective format after open. }
    property PixelFormat: TAVPixelFormat read FPixelFormat write FPixelFormat;
    property LastWidth: Integer read FLastWidth;
    property LastHeight: Integer read FLastHeight;
    property FrameIndex: Int64 read FFrameIndex;
  end;

var
  MJPEG_Encodec: PAVCodec;

function Fast_Encode_As_MJPEG(Input: TMRaster; output: TMS64): Boolean;

implementation

type
  { The list returned by avcodec_get_supported_config() is an int array
    terminated by AV_PIX_FMT_NONE. A fixed-size view is used because FPC does
    not index bare pointers without POINTERMATH, and the binding does not turn
    that switch on globally. Delphi rejects local type declarations in a method,
    so the view lives at unit scope. }
  TPixelFormatList = array [0 .. 1023] of TAVPixelFormat;
  PPixelFormatList = ^TPixelFormatList;

function Fast_Encode_As_MJPEG(Input: TMRaster; output: TMS64): Boolean;
var
  w: TFFMPEG_Writer;
begin
  Result := False;
  if not FFMPEGOK then
      exit;
  if Input = nil then
      exit;
  if output = nil then
      exit;
  w := TFFMPEG_Writer.Create(output);
  try
      { The old code ignored every step and returned True unconditionally, so a
        caller could not tell a broken MJPEG encoder from a good one. }
      if not w.OpenJPEGCodec(Input.Width, Input.Height) then
        begin
          DoStatus('Fast_Encode_As_MJPEG: could not open the MJPEG encoder for %dx%d', [Input.Width, Input.Height]);
          exit;
        end;
      if not w.EncodeRaster(Input) then
        begin
          DoStatus('Fast_Encode_As_MJPEG: encoding failed');
          exit;
        end;
      w.Flush;
      Result := True;
  finally
      DisposeObject(w);
  end;
end;

{ Codec name as a Pascal string; the cast is written explicitly because a plain
  string(PAnsiChar) cast is not portable between Delphi and FPC. }
function CodecName(const codec: PAVCodec): string;
begin
  if (codec <> nil) and (codec^.name <> nil) then
      Result := string(AnsiString(codec^.name))
  else
      Result := '<nil>';
end;

procedure TFFMPEG_Writer.ApplyOption(Sender: THashStringList; Name_: PSystemString; const V: SystemString);
var
  { Encoder options are ASCII keys with mostly ASCII values, but a value that
    carries a non Latin character has to reach libav as UTF-8 like every other
    string this unit hands over. }
  k8, v8: UTF8String;
  r: Integer;
begin
  if VideoCodecCtx = nil then
      exit;
  k8 := UTF8String(Name_^);
  v8 := UTF8String(V);
  r := av_opt_set(VideoCodecCtx, PAnsiChar(k8), PAnsiChar(v8), AV_OPT_SEARCH_CHILDREN);
  if r < 0 then
      DoStatus('TFFMPEG_Writer: option <%s> rejected by %s: %s',
      [string(Name_^), CodecName(VideoCodec), av_err2str(r)]);
end;

function TFFMPEG_Writer.ChoosePixelFormat(const codec: PAVCodec; const Want: TAVPixelFormat): TAVPixelFormat;
var
  cfg: Pointer;
  num, i: Integer;
  lst: PPixelFormatList;
  procedure Report(const why: string);
  begin
    DoStatus('TFFMPEG_Writer: %s, requested pix_fmt %d, using %d', [why, Ord(Want), Ord(Result)]);
  end;
begin
  Result := Want;
  if codec = nil then
      exit;
  if not Assigned(avcodec_get_supported_config) then
      exit;

  cfg := nil;
  num := 0;
  { avctx may be nil: the question is what the codec supports in general. }
  if avcodec_get_supported_config(nil, codec, AV_CODEC_CONFIG_PIX_FORMAT, 0, @cfg, @num) <> 0 then
      exit;
  if (cfg = nil) or (num <= 0) then
      exit;
  { Delphi does not accept Length() of a type identifier, so the fixed
    capacity is spelled out. }
  if num > 1024 then
      num := 1024;

  lst := PPixelFormatList(cfg);
  for i := 0 to num - 1 do
    if lst^[i] = Want then
        exit; // requested format is supported, nothing to do

  // Prefer the format every consumer can decode, then anything the codec offers.
  for i := 0 to num - 1 do
    if lst^[i] = AV_PIX_FMT_YUV420P then
      begin
        Result := AV_PIX_FMT_YUV420P;
        Report(Format('%s does not accept', [CodecName(codec)]));
        exit;
      end;

  for i := 0 to num - 1 do
    if (lst^[i] <> AV_PIX_FMT_NONE) and (lst^[i] <> AV_PIX_FMT_YUVJ420P) then
      begin
        Result := lst^[i];
        Report(Format('%s does not accept', [CodecName(codec)]));
        exit;
      end;
end;

function TFFMPEG_Writer.EnsureScaler(const SrcWidth, SrcHeight: Integer): Boolean;
begin
  Result := False;
  if (VideoCodecCtx = nil) or (Frame = nil) then
      exit;

  { sws_getCachedContext() returns a new context (or the same one when nothing
    changed), and gives ownership of the old context back to us on failure, so
    the assignment must always be kept. The destination format comes from the
    frame, not from FPixelFormat: on a hardware path FPixelFormat is a device
    format (VAAPI, D3D12 ...) that sws_scale() cannot write, while Frame is the
    system memory frame that gets uploaded afterwards. }
  SWS_CTX := sws_getCachedContext(SWS_CTX,
    SrcWidth, SrcHeight, AV_PIX_FMT_BGRA,
    Frame^.width, Frame^.height, TAVPixelFormat(Frame^.format),
    Integer(SWS_BILINEAR), nil, nil, nil);
  Result := SWS_CTX <> nil;
  if not Result then
      DoStatus('TFFMPEG_Writer: sws_getCachedContext failed (%dx%d BGRA -> %dx%d fmt %d)',
      [SrcWidth, SrcHeight, Frame^.width, Frame^.height, Frame^.format]);
end;

procedure TFFMPEG_Writer.WritePendingPackets;
var
  r: Integer;
begin
  { Seek to the end once, then append every packet the encoder produced. }
  FOutput.Position := FOutput.Size;
  while True do
    begin
      r := avcodec_receive_packet(VideoCodecCtx, AVPacket_Ptr);
      if (r = AVERROR_EAGAIN) or (r = AVERROR_EOF) then
          Break;
      if r < 0 then
        begin
          DoStatus('TFFMPEG_Writer: avcodec_receive_packet failed: %s', [av_err2str(r)]);
          Break;
        end;
      if AVPacket_Ptr^.size > 0 then
          FOutput.Write(PByte(AVPacket_Ptr^.data)^, AVPacket_Ptr^.size);
      av_packet_unref(AVPacket_Ptr);
    end;
end;

function TFFMPEG_Writer.Is_GPU_Encoder_Name(const AName: string; const ACodec_ID: TAVCodecID): Boolean;
var
  plans: TFFMPEG_GPU_Plans;
  i: Integer;
begin
  Result := False;
  plans := FFMPEG_GPU_Encoder_Plans(ACodec_ID, CurrentPlatform, nil);
  for i := 0 to High(plans) do
      if SameText(plans[i].Name, AName) then
          exit(True);
end;

{ Builds the device and the frame pool for a hardware pixel format. Called
  from InternalOpenCodec_ before avcodec_open2(), because VA-API, D3D12VA and
  Vulkan all refuse to open without hw_frames_ctx already in place. }
function TFFMPEG_Writer.Prepare_HW_Frames(const AWidth, AHeight: Integer): Boolean;
var
  err: string;
begin
  Result := False;
  FGPU_Device_Type := FFMPEG_GPU_Encoder_Device_For(VideoCodec, FPixelFormat);
  if FGPU_Device_Type = GPU_No_Device then
    begin
      DoStatus('TFFMPEG_Writer: %s wants %s frames but declares no device type',
        [CodecName(VideoCodec), string(AnsiString(av_get_pix_fmt_name(FPixelFormat)))]);
      exit;
    end;

  if not FFMPEG_GPU_Open_Device(FGPU_Device_Type, '', FDevice_Ref, err) then
    begin
      DoStatus('TFFMPEG_Writer: %s device unavailable: %s',
        [FFMPEG_GPU_Device_Type_Name(FGPU_Device_Type), err]);
      exit;
    end;

  FGPU_SW_Fmt := FFMPEG_GPU_Preferred_SW_Fmt(FPixelFormat);
  if not FFMPEG_GPU_Make_HW_Frames(FDevice_Ref, FPixelFormat, FGPU_SW_Fmt,
    AWidth, AHeight, FHW_Frames_Ref, err) then
    begin
      DoStatus('TFFMPEG_Writer: %s frame pool for %dx%d failed: %s',
        [FFMPEG_GPU_Device_Type_Name(FGPU_Device_Type), AWidth, AHeight, err]);
      exit;
    end;

  VideoCodecCtx^.hw_frames_ctx := av_buffer_ref(FHW_Frames_Ref);
  VideoCodecCtx^.pix_fmt := FPixelFormat;
  Result := True;
end;

{ Tries every hardware encoder the platform offers, in the order Z.FFMPEG.GPU
  ranked them. A candidate that cannot even be found in this build is skipped;
  one that is found but fails to open is reported and the next is tried. }
function TFFMPEG_Writer.OpenCodec_GPU(const ACodec_ID: TAVCodecID;
  const Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax: Integer;
  const Bitrate: Int64): Boolean;
var
  plans: TFFMPEG_GPU_Plans;
  i: Integer;
  codec: PAVCodec;
  name_: PAnsiChar;
  tried: string;
begin
  Result := False;
  plans := FFMPEG_GPU_Encoder_Plans(ACodec_ID, CurrentPlatform, nil);
  tried := '';
  for i := 0 to High(plans) do
    begin
      name_ := PAnsiChar(AnsiString(plans[i].Name));
      codec := avcodec_find_encoder_by_name(name_);
      if codec = nil then
          continue; // not compiled into this build
      if InternalOpenCodec_(codec, Width, Height, PSF, gop, bFrame,
        quantizerMin, quantizerMax, Bitrate) then
        begin
          FGPU_Active := True;
          FGPU_Encoder_Name := plans[i].Name;
          DoStatus('TFFMPEG_Writer: hardware encoder %s (%s) opened for %dx%d',
            [plans[i].Name, FFMPEG_GPU_Vendor_Name(plans[i].Vendor), Width, Height]);
          exit(True);
        end;
      if tried <> '' then
          tried := tried + ', ';
      tried := tried + plans[i].Name;
    end;

  if tried = '' then
      DoStatus('TFFMPEG_Writer: no hardware encoder path on this machine, using the software encoder')
  else
      DoStatus('TFFMPEG_Writer: hardware encoders refused (%s), using the software encoder', [tried]);
end;

function TFFMPEG_Writer.InternalOpenCodec_(const codec: PAVCodec; const Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax: Integer; const Bitrate: Int64): Boolean;
var
  r, w_, h_, psf_: Integer;

begin
  Result := False;
  { Remember what was asked for before anything can fail: Degrade_To_Software
    needs the exact request, not the encoder that happened to answer it. }
  if codec <> nil then
      FReq_Codec_ID := codec^.id
  else
      FReq_Codec_ID := AV_CODEC_ID_NONE;
  FReq_Width := Width;
  FReq_Height := Height;
  FReq_PSF := PSF;
  FReq_Gop := gop;
  FReq_BFrame := bFrame;
  FReq_QMin := quantizerMin;
  FReq_QMax := quantizerMax;
  FReq_Bitrate := Bitrate;
  if codec = nil then
    begin
      DoStatus('TFFMPEG_Writer: encoder not found');
      exit;
    end;

  { Starting from a clean object state makes every failure path below trivial:
    CloseCodec() knows exactly what exists. It does not touch VideoCodec, so the
    pointer is stored before the cleanup. }
  CloseCodec;
  VideoCodec := codec;
  FGPU_Active := False;
  FGPU_Encoder_Name := '';

  if (Width <= 0) or (Height <= 0) then
    begin
      DoStatus('TFFMPEG_Writer: invalid size %dx%d', [Width, Height]);
      exit;
    end;

  { Most encoders require even dimensions for 4:2:0; round down once and use the
    rounded values everywhere (context, frame, scaler, LastWidth/Height). }
  w_ := Width - (Width mod 2);
  h_ := Height - (Height mod 2);
  psf_ := PSF;
  if psf_ <= 0 then
      psf_ := 25;

  VideoCodecCtx := avcodec_alloc_context3(VideoCodec);
  if VideoCodecCtx = nil then
    begin
      DoStatus('TFFMPEG_Writer: avcodec_alloc_context3 failed');
      exit;
    end;

  AVPacket_Ptr := av_packet_alloc();
  if AVPacket_Ptr = nil then
    begin
      DoStatus('TFFMPEG_Writer: av_packet_alloc failed');
      CloseCodec;
      exit;
    end;

  FPixelFormat := ChoosePixelFormat(VideoCodec, FPixelFormat);

  VideoCodecCtx^.bit_rate := Bitrate;
  VideoCodecCtx^.width := w_;
  VideoCodecCtx^.height := h_;
  VideoCodecCtx^.time_base.num := 1;
  VideoCodecCtx^.time_base.den := psf_;
  VideoCodecCtx^.framerate.num := psf_;
  VideoCodecCtx^.framerate.den := 1;
  VideoCodecCtx^.gop_size := gop;
  VideoCodecCtx^.max_b_frames := bFrame;
  VideoCodecCtx^.pix_fmt := FPixelFormat;
  VideoCodecCtx^.qmin := quantizerMin;
  VideoCodecCtx^.qmax := quantizerMax;

  { A hardware pixel format means the encoder cannot take system memory at all:
    the device and the frame pool have to exist before avcodec_open2(). }
  if FFMPEG_GPU_Is_HW_Pix_Fmt(FPixelFormat) then
      if not Prepare_HW_Frames(w_, h_) then
        begin
          CloseCodec;
          exit;
        end;

  { Options are applied to the codec context with av_opt_set() and
    AV_OPT_SEARCH_CHILDREN, which reaches the private option table of the
    encoder (libx264's "preset", nvenc's "rc", ...). This is preferable to
    building an AVDictionary: each option is either accepted or reported by
    name, instead of silently travelling to avcodec_open2() where a typo only
    shows up as a generic failure. }
  if FAddional_Options.Count > 0 then
      FAddional_Options.ProgressM(ApplyOption);

  r := avcodec_open2(VideoCodecCtx, VideoCodec, nil);
  if r < 0 then
    begin
      DoStatus('TFFMPEG_Writer: avcodec_open2(%s) failed: %s', [CodecName(VideoCodec), av_err2str(r)]);
      CloseCodec;
      exit;
    end;

  Frame := av_frame_alloc();
  FrameRGB := av_frame_alloc();
  if (FrameRGB = nil) or (Frame = nil) then
    begin
      DoStatus('TFFMPEG_Writer: av_frame_alloc failed');
      CloseCodec;
      exit;
    end;

  { On a hardware path Frame is deliberately the *system memory* frame that
    sws_scale() fills and that is then uploaded with av_hwframe_transfer_data();
    the device frame is allocated per picture in EncodeRaster(). }
  if FHW_Frames_Ref <> nil then
      Frame^.format := Ord(FGPU_SW_Fmt)
  else
      Frame^.format := Ord(VideoCodecCtx^.pix_fmt);
  Frame^.width := VideoCodecCtx^.width;
  Frame^.height := VideoCodecCtx^.height;
  Frame^.pts := 0;

  r := av_frame_get_buffer(Frame, 32);
  if r < 0 then
    begin
      DoStatus('TFFMPEG_Writer: av_frame_get_buffer failed: %s', [av_err2str(r)]);
      CloseCodec;
      exit;
    end;

  { Descriptor only: no buffer, data[0] is redirected at the caller's raster for
    the duration of one sws_scale() call. }
  FrameRGB^.format := Ord(AV_PIX_FMT_BGRA);
  FrameRGB^.width := Frame^.width;
  FrameRGB^.height := Frame^.height;

  FLastWidth := w_;
  FLastHeight := h_;
  FFrameIndex := 0;
  FEncodeNum := 0;
  { Nothing has been written yet: this is the point a later failure can roll
    back to without corrupting the stream. }
  FOpen_Pos := FOutput.Position;
  FOpen_Size := FOutput.Size;
  Result := True;
end;

function TFFMPEG_Writer.Degrade_To_Software: Boolean;
var
  sw: PAVCodec;
begin
  Result := False;
  if FDegrading then
      exit;
  { Rolling back needs the stream to still be where the codec opened. In
    practice the first picture fails before any packet exists, so this holds;
    when it does not, a hardware header followed by a software header would be
    worse than the error the caller is about to see. }
  if FOutput.Size > FOpen_Size then
    begin
      DoStatus('TFFMPEG_Writer: %s already wrote %d bytes, cannot switch to software mid-stream',
        [FGPU_Encoder_Name, FOutput.Size - FOpen_Size]);
      exit;
    end;
  FDegrading := True;
  try
      DoStatus('TFFMPEG_Writer: %s stopped accepting pictures, switching to the software encoder',
        [FGPU_Encoder_Name]);
      CloseCodec;
      FGPU_Active := False;
      FGPU_Encoder_Name := '';
      FOutput.Position := FOpen_Pos;
      sw := nil;
      if FReq_Codec_ID <> AV_CODEC_ID_NONE then
          sw := avcodec_find_encoder(FReq_Codec_ID);
      if sw = nil then
        begin
          DoStatus('TFFMPEG_Writer: no software encoder for codec id %d', [Integer(FReq_Codec_ID)]);
          exit;
        end;
      Result := InternalOpenCodec_(sw, FReq_Width, FReq_Height, FReq_PSF, FReq_Gop,
        FReq_BFrame, FReq_QMin, FReq_QMax, FReq_Bitrate);
      if Result then
        begin
          FGPU_Active := False;
          FGPU_Encoder_Name := CodecName(VideoCodec);
          DoStatus('TFFMPEG_Writer: degraded to the software encoder %s', [FGPU_Encoder_Name]);
        end
      else
          DoStatus('TFFMPEG_Writer: the software encoder refused the same parameters, encoding is off');
  finally
      FDegrading := False;
  end;
end;

function TFFMPEG_Writer.InternalOpenCodec(const codec: PAVCodec; const Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax: Integer; const Bitrate: Int64): Boolean;
begin
  try
      Result := InternalOpenCodec_(codec, Width, Height, PSF, gop, bFrame, quantizerMin, quantizerMax, Bitrate);
  except
      on e: Exception do
        begin
          DoStatus('TFFMPEG_Writer: %s', [e.Message]);
          Result := False;
        end;
  end;
end;

constructor TFFMPEG_Writer.Create(output_: TCore_Stream);
begin
  inherited Create;
  FAddional_Options := THashStringList.Create;
  VideoCodecCtx := nil;
  VideoCodec := nil;
  AVPacket_Ptr := nil;
  Frame := nil;
  FrameRGB := nil;
  SWS_CTX := nil;
  FOutput := output_;
  FAutoFreeOutput := False;
  FPixelFormat := AV_PIX_FMT_YUV420P;
  FLastWidth := 0;
  FLastHeight := 0;
  FFrameIndex := 0;
  FEncodeNum := 0;
  { The one switch starts at the library-wide default, so a program that
    enables GPU acceleration for everything can do it in one line. }
  FGPU_Requested := FFMPEG_GPU_Default;
  FGPU_Active := False;
  FGPU_Encoder_Name := '';
  FGPU_Device_Type := GPU_No_Device;
  FTest_Fake_Active := False;
  FTest_Drop_First := False;
  FTest_Had_Fake := False;
  FDevice_Ref := nil;
  FHW_Frames_Ref := nil;
  FGPU_Frame := nil;
  FGPU_SW_Fmt := AV_PIX_FMT_NONE;
  FReq_Codec_ID := AV_CODEC_ID_NONE;
  FReq_Width := 0;
  FReq_Height := 0;
  FReq_PSF := 0;
  FReq_Gop := 0;
  FReq_BFrame := 0;
  FReq_QMin := 0;
  FReq_QMax := 0;
  FReq_Bitrate := 0;
  FOpen_Pos := 0;
  FOpen_Size := 0;
  FDegrading := False;
  Critical := TCritical.Create(ClassName + '.Critical');
end;

destructor TFFMPEG_Writer.Destroy;
begin
  CloseCodec;
  if FAutoFreeOutput then
      DisposeObject(FOutput);
  DisposeObject(FAddional_Options);
  DisposeObject(Critical);
  inherited Destroy;
end;

class procedure TFFMPEG_Writer.PrintEncodec;
var
  opaque: Pointer;
  codec: PAVCodec;
begin
  { av_codec_next() no longer exists; iterate until the library returns nil. }
  opaque := nil;
  codec := av_codec_iterate(@opaque);
  while codec <> nil do
    begin
      if av_codec_is_encoder(codec) = 1 then
          DoStatus('ID[%d] Name[%s] %s', [Integer(codec^.id), CodecName(codec), string(codec^.long_name)]);
      codec := av_codec_iterate(@opaque);
    end;
end;

function TFFMPEG_Writer.OpenCodec(const codec_name: U_String; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean;
var
  tmp: Pointer;
  codec: PAVCodec;
begin
  { PixelFormat is left alone: the caller may have selected one on purpose.
    An explicit name always wins over the automatic list - that is what keeps
    existing callers that pass 'h264_nvenc' themselves working unchanged. }
  tmp := codec_name.BuildAnsiChar();
  try
      codec := avcodec_find_encoder_by_name(tmp);
      Result := InternalOpenCodec(codec, Width, Height, PSF, gop, bFrame, 2, 31, Bitrate);
      { ... but a name is a request, not a guarantee. With the GPU switch on,
        a hardware name that cannot open must not turn into a failed open: the
        caller asked for acceleration, not for that exact encoder. }
      if (not Result) and FGPU_Requested and (codec <> nil) then
        begin
          DoStatus('TFFMPEG_Writer: requested encoder %s is not usable here, trying the software encoder of the same codec',
            [string(codec_name)]);
          Result := InternalOpenCodec(avcodec_find_encoder(codec^.id), Width, Height,
            PSF, gop, bFrame, 2, 31, Bitrate);
        end;
  finally
      U_String.FreeAnsiChar(tmp);
  end;
  if Result then
    begin
      FGPU_Encoder_Name := CodecName(VideoCodec);
      FGPU_Active := FFMPEG_GPU_Is_HW_Pix_Fmt(FPixelFormat) or
        Is_GPU_Encoder_Name(FGPU_Encoder_Name, VideoCodec^.id);
      if not FGPU_Active then
          DoStatus('TFFMPEG_Writer: using the software encoder %s', [FGPU_Encoder_Name]);
    end;
end;

function TFFMPEG_Writer.OpenCodec(const codec_id: TAVCodecID; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean;
begin
  { The single switch: with GPU on, try every hardware encoder this machine
    can plausibly run before touching the software one. }
  if FGPU_Requested then
    if OpenCodec_GPU(codec_id, Width, Height, PSF, gop, bFrame, 2, 31, Bitrate) then
        exit(True);

  Result := InternalOpenCodec(avcodec_find_encoder(codec_id), Width, Height, PSF, gop, bFrame, 2, 31, Bitrate);
  if Result then
    begin
      FGPU_Active := FFMPEG_GPU_Is_HW_Pix_Fmt(FPixelFormat);
      FGPU_Encoder_Name := CodecName(VideoCodec);
      if not FGPU_Active then
          DoStatus('TFFMPEG_Writer: using the software encoder %s', [FGPU_Encoder_Name]);
    end;
end;

function TFFMPEG_Writer.OpenH264Codec(const Width, Height, PSF: Integer; const Bitrate: Int64): Boolean;
begin
  Result := OpenCodec(AV_CODEC_ID_H264, Width, Height, PSF, PSF div 2, 1, Bitrate);
end;

function TFFMPEG_Writer.OpenH264Codec(const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean;
begin
  Result := OpenCodec(AV_CODEC_ID_H264, Width, Height, PSF, gop, bFrame, Bitrate);
end;

function TFFMPEG_Writer.OpenH264Codec(const codec_name: U_String; const Width, Height, PSF: Integer; const Bitrate: Int64): Boolean;
begin
  Result := OpenCodec(codec_name, Width, Height, PSF, PSF div 2, 1, Bitrate);
end;

function TFFMPEG_Writer.OpenH264Codec(const codec_name: U_String; const Width, Height, PSF, gop, bFrame: Integer; const Bitrate: Int64): Boolean;
begin
  Result := OpenCodec(codec_name, Width, Height, PSF, gop, bFrame, Bitrate);
end;

function TFFMPEG_Writer.OpenJPEGCodec(const Width, Height, quantizerMin, quantizerMax: Integer): Boolean;
begin
  { JPEG is full range by definition; YUVJ420P is the deprecated-but-supported
    spelling of "YUV420P, full range" and is what libavcodec's mjpeg accepts. }
  FPixelFormat := AV_PIX_FMT_YUVJ420P;

  if MJPEG_Encodec = nil then
      MJPEG_Encodec := avcodec_find_encoder(AV_CODEC_ID_MJPEG);

  Result := InternalOpenCodec(MJPEG_Encodec, Width, Height, 25, 1, 0, quantizerMin, quantizerMax, 1024 * 1024);
end;

function TFFMPEG_Writer.OpenJPEGCodec(const Width, Height: Integer): Boolean;
begin
  Result := OpenJPEGCodec(Width, Height, 2, 31);
end;

procedure TFFMPEG_Writer.CloseCodec;
begin
  { Free in dependency order: the scaler only holds geometry, the frames and the
    packet may hold libav buffers, the context owns references to both. }
  if SWS_CTX <> nil then
    begin
      sws_freeContext(SWS_CTX);
      SWS_CTX := nil;
    end;

  if FrameRGB <> nil then
    begin
      av_frame_free(@FrameRGB);
      FrameRGB := nil;
    end;

  if Frame <> nil then
    begin
      av_frame_free(@Frame);
      Frame := nil;
    end;

  if AVPacket_Ptr <> nil then
    begin
      av_packet_free(@AVPacket_Ptr);
      AVPacket_Ptr := nil;
    end;

  if VideoCodecCtx <> nil then
    begin
      avcodec_free_context(@VideoCodecCtx);
      VideoCodecCtx := nil;
    end;

  { Hardware path teardown: the device frame, then the frame pool, then the
    device itself. The codec context released its own reference above. }
  if FGPU_Frame <> nil then
    begin
      av_frame_free(@FGPU_Frame);
      FGPU_Frame := nil;
    end;

  if FHW_Frames_Ref <> nil then
    begin
      av_buffer_unref(@FHW_Frames_Ref);
      FHW_Frames_Ref := nil;
    end;

  if FDevice_Ref <> nil then
    begin
      av_buffer_unref(@FDevice_Ref);
      FDevice_Ref := nil;
    end;

  FGPU_SW_Fmt := AV_PIX_FMT_NONE;
  FGPU_Device_Type := GPU_No_Device;

  { VideoCodec is borrowed from the library and must survive CloseCodec: the
    open path stores it first and reopens afterwards. }
end;

procedure TFFMPEG_Writer.Set_Tolerance_Fault(const AFake_Active, ADrop_First: Boolean);
begin
  FTest_Fake_Active := AFake_Active;
  FTest_Drop_First := ADrop_First;
  FTest_Had_Fake := False;
end;

function TFFMPEG_Writer.EncodeRaster(raster: TMRaster; var Updated: Integer): Boolean;
begin
  Result := False;
  if (FrameRGB = nil) or (Frame = nil) or (VideoCodecCtx = nil) or (AVPacket_Ptr = nil) then
      exit;
  if (raster = nil) or (raster.Bits = nil) or (raster.Width <= 0) or (raster.Height <= 0) then
      exit;

  { Test injection: claim the hardware path on the first picture. Only the
    observation flag is faked; the codec really open stays the software one,
    so everything the fallback does - close, roll back, reopen - is real. }
  if FTest_Fake_Active and (FFrameIndex = 0) and (not FGPU_Active) then
    begin
      FGPU_Active := True;
      FGPU_Encoder_Name := 'test-fake-hardware';
      FTest_Had_Fake := True;
    end;

  Critical.Lock;
  try
      Result := EncodeRaster_Locked(raster, Updated);
      { The one failure a hardware encoder can still surprise us with: it
        opened, then refused the very first picture (a device that cannot
        allocate the surface, a driver that lied at open time). Nothing has
        been written to the stream yet, so it can be redone in software and the
        caller never learns that a GPU was involved. }
      if (not Result) and FGPU_Active and (FFrameIndex = 0) and (not FDegrading) then
        if Degrade_To_Software then
          begin
            Result := EncodeRaster_Locked(raster, Updated);
            if Result then
                FTest_Had_Fake := False;
          end;
  finally
      Inc(FEncodeNum);
      Critical.UnLock;
  end;
end;

{ The actual one-frame encode. Assumes the lock is held and the encoder open. }
function TFFMPEG_Writer.EncodeRaster_Locked(raster: TMRaster; var Updated: Integer): Boolean;
var
  r: Integer;
  scaled: Integer;
begin
  Result := False;
  if not EnsureScaler(raster.Width, raster.Height) then
      exit;

  { Test injection: the first picture is refused exactly where a real device
    would refuse it, before anything reaches the encoder. }
  if FTest_Drop_First and (FFrameIndex = 0) and FGPU_Active and (not FDegrading) then
    begin
      DoStatus('TFFMPEG_Writer.EncodeRaster: injected hardware submit failure');
      exit;
    end;

    { The encoder may still hold a reference to the previous contents of Frame.
      Ask libav for a private copy *before* writing into it: the old order
      (sws_scale first, make_writable afterwards) could overwrite a buffer the
      encoder was reading. }
    r := av_frame_make_writable(Frame);
    if r < 0 then
      begin
        DoStatus('TFFMPEG_Writer.EncodeRaster: av_frame_make_writable failed: %s', [av_err2str(r)]);
        exit;
      end;

    // Borrow the caller's pixels for the duration of the conversion only.
    FrameRGB^.data[0] := PByte(raster.Bits);
    FrameRGB^.linesize[0] := raster.Width * SizeOf(TRColor);
    FrameRGB^.width := raster.Width;
    FrameRGB^.height := raster.Height;

    scaled := sws_scale(SWS_CTX, av_frame_data_ptr(FrameRGB), av_frame_line_ptr(FrameRGB), 0, raster.Height, av_frame_data_ptr(Frame), av_frame_line_ptr(Frame));
    if scaled <> Frame^.height then
      begin
        DoStatus('TFFMPEG_Writer.EncodeRaster: sws_scale produced %d of %d lines', [scaled, Frame^.height]);
        exit;
      end;

    Frame^.pts := FFrameIndex;

    if FHW_Frames_Ref <> nil then
      begin
        { Device path: fetch one surface from the pool, upload the system
          memory picture into it, submit that. The frame is released straight
          after the call because avcodec_send_frame() takes its own reference
          while the encoder still needs the surface. }
        if FGPU_Frame = nil then
            FGPU_Frame := av_frame_alloc();
        if FGPU_Frame = nil then
          begin
            DoStatus('TFFMPEG_Writer.EncodeRaster: av_frame_alloc for the device frame failed');
            exit;
          end;
        av_frame_unref(FGPU_Frame);
        r := av_hwframe_get_buffer(FHW_Frames_Ref, FGPU_Frame, 0);
        if r < 0 then
          begin
            DoStatus('TFFMPEG_Writer.EncodeRaster: av_hwframe_get_buffer failed: %s', [av_err2str(r)]);
            exit;
          end;
        r := av_hwframe_transfer_data(FGPU_Frame, Frame, 0);
        if r < 0 then
          begin
            DoStatus('TFFMPEG_Writer.EncodeRaster: upload to %s failed: %s',
              [FFMPEG_GPU_Device_Type_Name(FGPU_Device_Type), av_err2str(r)]);
            exit;
          end;
        FGPU_Frame^.pts := FFrameIndex;
        r := avcodec_send_frame(VideoCodecCtx, FGPU_Frame);
      end
    else
        r := avcodec_send_frame(VideoCodecCtx, Frame);

    if r < 0 then
      begin
        DoStatus('TFFMPEG_Writer.EncodeRaster: avcodec_send_frame failed: %s', [av_err2str(r)]);
        exit;
      end;

    WritePendingPackets;

    Result := True;
    Inc(FFrameIndex);
    Inc(Updated);
end;

function TFFMPEG_Writer.EncodeRaster(raster: TMRaster): Boolean;
var
  Updated: Integer;
begin
  Updated := 0;
  Result := EncodeRaster(raster, Updated);
end;

procedure TFFMPEG_Writer.Flush;
var
  r: Integer;
begin
  Critical.Lock;
  try
    if VideoCodecCtx = nil then
        exit;

    (*
      avcodec_send_frame(ctx, nil) enters draining mode: the encoder emits every
      packet it still holds. Once draining, further frame submits return
      AVERROR_EOF, so avcodec_flush_buffers() is called afterwards to put the
      codec back into a usable state (the old code did the same, but without
      freeing the packets it wrote).
    *)
    r := avcodec_send_frame(VideoCodecCtx, nil);
    if r < 0 then
      begin
        DoStatus('TFFMPEG_Writer.Flush: avcodec_send_frame(nil) failed: %s', [av_err2str(r)]);
        exit;
      end;

    WritePendingPackets;
    avcodec_flush_buffers(VideoCodecCtx);
  finally
      Critical.UnLock;
  end;
end;

function TFFMPEG_Writer.Size: Int64;
begin
  Result := LockOutput().Size;
  UnLockOutoput();
end;

function TFFMPEG_Writer.LockOutput: TCore_Stream;
begin
  Critical.Lock;
  Result := FOutput;
end;

procedure TFFMPEG_Writer.UnLockOutoput;
begin
  Critical.UnLock;
end;

initialization

if FFMPEGOK then
    MJPEG_Encodec := avcodec_find_encoder(AV_CODEC_ID_MJPEG);

end.
