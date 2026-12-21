unit Z.FFMPEG.Reader;

{ ****************************************************************************** }
{ * FFmpeg 9.0.2 demuxer / decoder                                             * }
{ ****************************************************************************** }
(*
 * Port of the 4.0 based reader to FFmpeg 9.0.2. The public surface is kept
 * byte for byte compatible, because zAI and the extraction helpers call it.
 * Behaviour is intentionally the same as before except where the old behaviour
 * was a defect; each of those is listed here, because a silent change would be
 * worse than a documented one.
 *
 *  1. AVStream has no codec context in 8.0+. Parameters travel through
 *     codecpar and every decoder owns its AVCodecContext
 *     (avcodec_alloc_context3 + avcodec_parameters_to_context + free). The old
 *     code borrowed the stream's context, which does not exist any more.
 *  2. avpicture_get_size / avpicture_fill were removed. BGRA frames are
 *     allocated with av_image_alloc, which also provides the correct linesize
 *     (the old "* 4" over-allocation is gone).
 *  3. avcodec_receive_frame returning AVERROR_EOF used to flush and `continue`
 *     inside the receive loop - an endless loop on a drained decoder. EOF now
 *     ends the loop and is remembered, so a second call does not spin either.
 *  4. The reading code no longer recurses (it used to re-enter itself with a
 *     "repair" counter and could hand a stale result to its caller). One loop,
 *     no stack growth, no repair mode.
 *  5. A packet that fails to decode is logged and skipped instead of aborting
 *     the whole stream.
 *  6. `ReadFrame__` ended with an unconditional `primary_output.Reset`, so a
 *     caller that passed nil was dereferenced. Removed.
 *  7. The second output raster took the *primary* BGRA buffer but the second
 *     dimensions - out of range reads and the wrong picture. It now reads
 *     FSecond_FrameRGB, its own buffer and its own linesize.
 *  8. Current time came from the demuxed packet's pts, which for B-frame
 *     streams is neither the frame's presentation time nor monotonic. It is
 *     now the frame's best_effort_timestamp (falling back to its pts), scaled
 *     with the stream time base, and AV_NOPTS_VALUE is ignored instead of
 *     forcing a zero.
 *  9. Seek() did not flush the decoder, so frames from the previous position
 *     could still be delivered. Both contexts are flushed now, and seeking goes
 *     to the video stream in its own time base with AVSEEK_FLAG_BACKWARD, which
 *     lands on a keyframe at or before the request instead of anywhere.
 * 10. Total frame count relied on AVStream.nb_frames, which is 0 for most
 *     streams. It falls back to duration * frame rate.
 * 11. av_frame_free / av_packet_free / avcodec_free_context replace av_free /
 *     av_free_packet / avcodec_close: the old calls leaked every buffer libav
 *     had attached to the object.
 * 12. The push decoder (TFFMPEG_VideoStreamReader) never drained at end of
 *     stream, so the last frames were lost. Drain() feeds the parser and the
 *     decoder with an end marker and pushes the remaining frames into the pool.
 *
 * Anything below that looks like the old code is the old code on purpose.
 *)

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.UnicodeMixedLib, Z.MemoryStream, Z.ListEngine,
  Z.Status,
  Z.MemoryRaster, Z.FFMPEG, Z.FFMPEG.GPU;

const
  { The historical constants are still published because existing callers pass
    them by hand; the automatic path (WorkOnGPU / the Used_GPU argument) no
    longer uses them: it asks Z.FFMPEG.GPU for every backend this machine can
    run, on every platform. }
  h264_gpu_decoder = 'h264_cuvid'; // nvidia: h264_cuvid, intel: h264_qsv
  h265_gpu_decoder = 'hevc_cuvid'; // nvidia: hevc_cuvid, intel: hevc_qsv

type
  TFFMPEG_Reader = class;
  TFFMPEG_VideoStreamReader = class;

  TFFMPEG_Reader = class(TCore_Object_Intermediate)
  private
    FVideoSource: TPascalString;
    { Which frame the scaler currently expects, so a decoder that changes its
      output format (hardware after the first frame, or a mid-stream format
      switch) rebuilds it instead of feeding sws_scale() the wrong layout. }
    FSWS_Src_Fmt: TAVPixelFormat;
    FSWS_Src_Width, FSWS_Src_Height: Integer;
    { Hardware decoding: the device pixel format the decoder was told to
      produce, the device it was created on, and the system memory mirror the
      frames are downloaded into before scaling. }
    FGPU_Requested: Boolean;
    FGPU_Active: Boolean;
    FGPU_Backend: string;
    FGPU_Device_Type: Integer;
    FGPU_Pix_Fmt: TAVPixelFormat;
    FGPU_SW_Frame: PAVFrame;
    FGPU_Fallback_Done: Boolean;
    FGPU_Verified: Boolean;
    { Socket I/O timeout for network sources, in microseconds.  A live link
      fails by going quiet, not by closing, so without this a read parks inside
      the demuxer for ever and the caller cannot tell a stalled camera from a
      working one. }
    FIO_Timeout_US: Int64;
    { Set while a hardware failure is being transposed into a software reopen,
      so the reopen's own pre-roll cannot trigger the same degrade again. }
    FIn_Degrade: Boolean;
    FFormatCtx: PAVFormatContext;
    FVideoCodecCtx: PAVCodecContext;
    FAudioCodecCtx: PAVCodecContext;
    FVideoCodec: PAVCodec;
    FAudioCodec: PAVCodec;
    FFrame: PAVFrame;
    // transform FFrame
    FFrameRGB: PAVFrame;
    FFrameRGB_buffer: PByte;
    FSWS_CTX: PSwsContext;
    // transform second FFrame
    FSecond_FrameRGB: PAVFrame;
    FSecond_FrameRGB_buffer: PByte;
    FSecond_SWS_CTX: PSwsContext;
    // stream info
    VideoStreamIndex: integer;
    AudioStreamIndex: integer;
    VideoStream: PAVStream;
    // packet
    AVPacket_ptr: PAVPacket;
    // state
    FEof: Boolean;
    { A frame decoded by Seek's pre-roll, waiting to be returned by the next
      read instead of being decoded twice or dropped. }
    FPending: Boolean;
    { The decoder already received its end marker. Without this flag the
      marker would be sent again on every read after the end and the decoder
      would answer with an error instead of the frames it still holds. }
    FEof_Flushed: Boolean;
    function Source_Frame: PAVFrame;
    function Get_IO_Timeout_MS: Integer;
    procedure Set_IO_Timeout_MS(const Value: Integer);
    function Ensure_SWS_For(const ASrc: PAVFrame): Boolean;
    function Open_Decoder_GPU(const codec: PAVCodec; const par: PAVCodecParameters;
      const Codec_Param: string; const Codec_ID: TAVCodecID): PAVCodecContext;
    procedure Note_SWS_Source(const AFmt: TAVPixelFormat; const AW, AH: Integer);
    { The demux/decode loop itself; AHard_Error reports a decoder error that is
      not EAGAIN/EOF, which is the signal a hardware decoder has given up. }
    function InternalReadFrame_Try(primary_output, second_output: TMRaster;
      RasterizationCopy_: Boolean; out AHard_Error: Boolean): Boolean;
    { Reopens the same source on the software decoder and seeks back to ATarget.
      Used when hardware decoding failed after it had been running. }
    function Degrade_To_Software(const ATarget: Double): Boolean;
    function InternalReadFrame(primary_output, second_output: TMRaster; RasterizationCopy_: Boolean): Boolean;
  public
    Prefix_info: SystemString;
    Current: Double;
    Current_Frame: int64;
    Width, Height: integer;
    Second_Width, Second_Height: integer;
    Decoded_Memory_Size: int64;
    property VideoSource: TPascalString read FVideoSource;
    { The single switch, for callers that open the reader without the
      Used_GPU argument. Read it back to see what was requested. }
    property WorkOnGPU: Boolean read FGPU_Requested write FGPU_Requested;
    { True when a hardware decoder really opened. }
    property GPU_Active: Boolean read FGPU_Active;
    { How long a single socket read may wait for data before it is reported as
      an error, in milliseconds.  Defaults to six seconds, which is long enough
      for a camera that reboots its RTSP session and short enough that a dead
      link is noticed while the operator is still looking at the window.  Set it
      to 0 to keep the old behaviour of waiting indefinitely. }
    property IO_Timeout_MS: Integer read Get_IO_Timeout_MS write Set_IO_Timeout_MS;
    { Human readable backend actually in use: 'd3d11va', 'vaapi',
      'h264_v4l2m2m', or 'software'. }
    property GPU_Backend: string read FGPU_Backend;
    { The frame the decoder itself produced, in system memory and in the
      decoder's own pixel format - before the sws_scale() to BGRA that fills
      the caller's raster. Valid until the next ReadFrame; nil before the
      first one. A quality tool that measures PSNR, SSIM or bit exactness has
      to read these planes: converting to BGRA and back adds a colour matrix
      round trip that would be measured as codec error. With hardware
      decoding this is the downloaded mirror, so the planes are readable. }
    property Decoded_Frame: PAVFrame read Source_Frame;

    constructor Create(const VideoSource_: TPascalString); overload;
    constructor Create(const VideoSource_: TPascalString; const Used_GPU_: Boolean); overload;
    constructor Create(const VideoSource_: TPascalString; const Used_GPU_: Boolean; const Codec_Param: TPascalString); overload;
    constructor Create(const Prefix_Info_, VideoSource_: TPascalString; const Used_GPU_: Boolean; const Codec_Param: TPascalString); overload;
    constructor Create(const Prefix_Info_, VideoSource_: TPascalString; const RTSP_Used_TCP_, Used_GPU_: Boolean; const Codec_Param: TPascalString); overload;
    destructor Destroy; override;

    class procedure PrintDecodec();

    procedure OpenVideo(const VideoSource_: TPascalString; RTSP_Used_TCP_, Used_GPU_: Boolean; const Codec_Param: TPascalString); overload;
    procedure OpenVideo(const VideoSource_: TPascalString; Used_GPU_: Boolean); overload;
    procedure OpenVideo(const VideoSource_: TPascalString); overload;
    procedure CloseVideo;

    procedure ResetFit(NewWidth, NewHeight: integer);
    procedure Reset_Fit_Second_Raster(New_Second_Width, New_Second_Height: integer);

    function NextFrame(): Boolean;
    function ReadFrame(primary_output: TMRaster; RasterizationCopy_: Boolean): Boolean; overload;
    function ReadFrame(primary_output, second_output: TMRaster; RasterizationCopy_: Boolean): Boolean; overload;

    procedure Seek(second: Double);
    function Total: Double;
    function CurrentStream_Total_Frame: int64;
    function CurrentStream_PerSecond_Frame(): Double;
    function CurrentStream_PerSecond_FrameRound(): integer;
    property PSF: Double read CurrentStream_PerSecond_Frame;
    property PSFRound: integer read CurrentStream_PerSecond_FrameRound;
    property RoundPSF: integer read CurrentStream_PerSecond_FrameRound;
    property PSF_I: integer read CurrentStream_PerSecond_FrameRound;
    property VideoCodec: PAVCodec read FVideoCodec;
  end;

  TOnWrite_Buffer_Before = procedure(Sender: TFFMPEG_VideoStreamReader; var p: Pointer; var siz: NativeUInt) of object;
  TOnWrite_Buffer_After = procedure(Sender: TFFMPEG_VideoStreamReader; p: Pointer; siz: NativeUInt; Decoded_Num: integer) of object;
  TOnVideo_Build_New_Raster = procedure(Sender: TFFMPEG_VideoStreamReader; Raster: TMRaster; var Save_To_Pool: Boolean) of object;

  TFFMPEG_VideoStreamReader = class(TCore_Object_Intermediate)
  private
    FVideoCodecCtx: PAVCodecContext;
    FVideoCodec: PAVCodec;
    FAVParser: PAVCodecParserContext;
    FAVPacket_ptr: PAVPacket;
    FFrame, FFrameRGB: PAVFrame;
    FFrameRGB_buffer: PByte;
    FSWS_CTX: PSwsContext;
    { Hardware decoding for the streaming reader: same switch, same policy as
      TFFMPEG_Reader, plus the system memory mirror hardware frames are
      downloaded into. }
    FGPU_Requested: Boolean;
    FGPU_Active: Boolean;
    FGPU_Backend: string;
    FGPU_Pix_Fmt: TAVPixelFormat;
    FGPU_SW_Frame: PAVFrame;
    FGPU_Verified: Boolean;
    FSWS_Src_Fmt: TAVPixelFormat;
    FSwapBuff: TMS64;
    FSerialized_Tool: TRasterSerialized;
    FAuto_Write_Serialized: Boolean;
    FVideoRasterPool: TMR_List;
    FEof: Boolean;
    { A JPEG is self delimiting: SOI..EOI is a whole picture. The generic
      AVCodecParser waits for the start of the *next* frame before it emits
      one, which costs a frame of latency: the first screen never appears and
      the last one is lost when the remote desktop goes static. For MJPEG the
      buffers are still passed to the decoder, but the frame boundaries are
      found here instead of being left to the parser. }
    FMJPEG_Stream: Boolean;
    function Source_Frame: PAVFrame;
    procedure Set_Serialized_Tool(const Value: TRasterSerialized);
    procedure Set_Auto_Write_Serialized(const Value: Boolean);
    function DecodeParsedPacket: integer; // returns the number of new rasters
    function DecodeFrameToPool: Boolean;  // hands one decoded FFrame to the pool
    function WriteBuffer_MJPEG: integer;  // whole-JPEG fast path of WriteBuffer
  protected
    procedure DoWrite_Buffer_Before(var p: Pointer; var siz: NativeUInt); virtual;
    procedure DoVideo_Build_New_Raster(Raster: TMRaster; var Save_To_Pool: Boolean); virtual;
    procedure DoWrite_Buffer_After(p: Pointer; siz: NativeUInt; Decoded_Num: integer); virtual;
    procedure InternalOpenDecodec(const codec: PAVCodec; const Codec_Param: U_String);
  public
    Critical: TCritical;
    Decoded_Memory_Size: int64;
    Last_Codec_Param: U_String;
    OnWrite_Buffer_Before: TOnWrite_Buffer_Before;
    OnVideo_Build_New_Raster: TOnVideo_Build_New_Raster;
    OnWrite_Buffer_After: TOnWrite_Buffer_After;

    constructor Create;
    destructor Destroy; override;

    // rasterization serialized.
    property Serialized: TRasterSerialized read FSerialized_Tool write Set_Serialized_Tool;
    property Serialized_Tool: TRasterSerialized read FSerialized_Tool write Set_Serialized_Tool;
    property Auto_Write_Serialized: Boolean read FAuto_Write_Serialized write Set_Auto_Write_Serialized;
    { The single switch for streamed input: set it before OpenDecodec(). }
    property GPU: Boolean read FGPU_Requested write FGPU_Requested;
    property GPU_Active: Boolean read FGPU_Active;
    property GPU_Backend: string read FGPU_Backend;

    class procedure PrintDecodec();

    procedure OpenDecodec(const codec_name: U_String); overload;
    procedure OpenDecodec(const codec_name, Codec_Param: U_String); overload;
    procedure OpenDecodec(const codec_id: TAVCodecID); overload;
    procedure OpenDecodec(const codec_id: TAVCodecID; const Codec_Param: U_String); overload;
    procedure OpenDecodec(); overload; // default decodec:AV_CODEC_ID_H264
    procedure OpenH265Decodec();
    procedure OpenH264Decodec();
    procedure OpenMJPEGDecodec();
    procedure CloseCodec;

    // parser and decode FFrame
    // return decode FFrame number on this step
    function WriteBuffer(p: Pointer; siz: NativeUInt): integer; overload;
    function WriteBuffer(stream_: TCore_Stream): integer; overload;

    { End of stream: drains the parser and the decoder, pushes the frames that
      are still inside them into the pool, and returns how many were produced.
      Call it after the last WriteBuffer(); the old unit simply lost those
      frames. The object stays usable (buffers are flushed afterwards). }
    function Drain: integer;

    function DecodedRasterNum: integer;
    function LockVideoPool: TMR_List;
    procedure UnLockVideoPool(freeRaster_: Boolean); overload;
    procedure UnLockVideoPool(); overload;
    procedure ClearVideoPool;
  end;

function ExtractVideoAsPasH264(VideoSource_: TPascalString; dest: TCore_Stream): integer; overload; // pascal native h264
function ExtractVideoAsPasH264(VideoSource_, DestH264: TPascalString): integer; overload; // pascal native h264

{ Same helpers with the hardware switch exposed. The decoded side may run on a
  hardware decoder; the Pascal h264 writer is software by design, so only the
  reader is affected there. Both fall back to software on their own, so
  Use_GPU=True is safe on a machine without a usable GPU. }
function ExtractVideoAsPasH264(VideoSource_: TPascalString; dest: TCore_Stream; Use_GPU: Boolean): integer; overload;
function ExtractVideoAsPasH264(VideoSource_, DestH264: TPascalString; Use_GPU: Boolean): integer; overload;

// hardware h264
function ExtractVideoAsH264(VideoSource_: TPascalString; dest: TCore_Stream; Bitrate: int64): integer; overload;
function ExtractVideoAsH264(VideoSource_: TPascalString; DestH264: TPascalString; Bitrate: int64): integer; overload;

{ Hardware on both sides when it is really there: hardware decode plus a
  hardware encoder, each with its own software fallback. }
function ExtractVideoAsH264(VideoSource_: TPascalString; dest: TCore_Stream; Bitrate: int64; Use_GPU: Boolean): integer; overload;
function ExtractVideoAsH264(VideoSource_: TPascalString; DestH264: TPascalString; Bitrate: int64; Use_GPU: Boolean): integer; overload;

var
  // Buffer size used for online video(rtsp/rtmp/http/https), 720p 1080p 2K 4K 8K support
  FFMPEG_Reader_BufferSize: integer;

implementation

uses Z.h264, Z.FFMPEG.Writer, Z.Geometry2D;

{ Codec name as a Pascal string; an explicit AnsiString cast is used because a
  plain string(PAnsiChar) cast is not portable between Delphi and FPC. }
function CodecName(const codec: PAVCodec): string;
begin
  if (codec <> nil) and (codec^.name <> nil) then
      Result := string(AnsiString(codec^.name))
  else
      Result := '<nil>';
end;

{ Applies "key=value" pairs (one per line, as produced by THashStringList.AsText)
  to a codec context. av_opt_set with AV_OPT_SEARCH_CHILDREN reaches the
  private option table of the codec, so a wrong name is reported here instead of
  turning into an anonymous open failure. }
procedure ApplyOptionsToContext(const ctx: PAVCodecContext; const Text_: string; const Tag: string);
var
  i, p: Integer;
  line_, key_, val_: string;
  r: Integer;

  procedure TakeLine(const s: string);
  var
    eq: Integer;
    k, v: string;
    kp, vp: Pointer;
    rr: Integer;
  begin
    k := Trim(s);
    if k = '' then
        exit;
    eq := Pos('=', k);
    if eq <= 0 then
        exit;
    v := Trim(Copy(k, eq + 1, MaxInt));
    k := Trim(Copy(k, 1, eq - 1));
    if (k = '') or (v = '') then
        exit;
    kp := TPascalString(k).BuildAnsiChar;
    vp := TPascalString(v).BuildAnsiChar;
    if (kp <> nil) and (vp <> nil) then
      begin
        rr := av_opt_set(ctx, kp, vp, AV_OPT_SEARCH_CHILDREN);
        if rr < 0 then
            DoStatus('%s decoder option <%s> rejected: %s', [Tag, k, av_err2str(rr)]);
      end;
    TPascalString.FreeAnsiChar(kp);
    TPascalString.FreeAnsiChar(vp);
  end;

begin
  if (ctx = nil) or (Text_ = '') then
      exit;
  line_ := '';
  p := 1;
  for i := 1 to Length(Text_) do
    begin
      if Text_[i] in [#10, #13, ';'] then
        begin
          TakeLine(line_);
          line_ := '';
        end
      else
          line_ := line_ + Text_[i];
    end;
  TakeLine(line_);
end;

{ Allocates a BGRA AVFrame with its own pixel buffer.
  FFmpeg 9.0's av_image_alloc returns the buffer size and writes the pointer
  into pointers[0] (older releases returned the pointer directly); the buffer
  is therefore taken from Frame^.data[0] and released with av_freep. }
function AllocBGRAFrame(const W, H: Integer; var Frame: PAVFrame; var Buffer: PByte): Boolean;
var
  r: Integer;
begin
  Result := False;
  Buffer := nil;
  Frame := av_frame_alloc();
  if Frame = nil then
      exit;
  r := av_image_alloc(av_frame_data_ptr(Frame), av_frame_line_ptr(Frame), W, H, AV_PIX_FMT_BGRA, 32);
  if r <= 0 then
    begin
      av_frame_free(@Frame);
      Frame := nil;
      exit;
    end;
  Buffer := Frame^.data[0];
  if Buffer = nil then
    begin
      av_frame_free(@Frame);
      Frame := nil;
      exit;
    end;
  Frame^.format := Ord(AV_PIX_FMT_BGRA);
  Frame^.width := W;
  Frame^.height := H;
  Result := True;
end;

{ Opens a decoder for the given codec and stream parameters. Returns nil on
  failure, having freed everything it allocated: the caller never sees a
  half-initialised context.

  When AHw_Device_Type is not GPU_No_Device the context is prepared for
  hardware decoding first: a device context is created, get_format is pointed
  at Z.FFMPEG.GPU so the decoder picks the device pixel format, and only then
  is avcodec_open2() called. Anything going wrong leaves a nil result, which
  is the caller's signal to try the next backend. }
function OpenDecoderContext(const codec: PAVCodec; const par: PAVCodecParameters;
  const Codec_Param: string; const Tag: string;
  const AHw_Device_Type: Integer = GPU_No_Device;
  const AHw_Pix_Fmt: TAVPixelFormat = AV_PIX_FMT_NONE): PAVCodecContext;
var
  ctx: PAVCodecContext;
  r: Integer;
  dev: PAVBufferRef;
  err: string;
begin
  Result := nil;
  if codec = nil then
    begin
      DoStatus('%s decoder not found', [Tag]);
      exit;
    end;
  ctx := avcodec_alloc_context3(codec);
  if ctx = nil then
    begin
      DoStatus('%s avcodec_alloc_context3 failed', [Tag]);
      exit;
    end;
  if par <> nil then
    begin
      r := avcodec_parameters_to_context(ctx, par);
      if r < 0 then
        begin
          DoStatus('%s avcodec_parameters_to_context failed: %s', [Tag, av_err2str(r)]);
          avcodec_free_context(@ctx);
          exit;
        end;
    end;

  if AHw_Device_Type <> GPU_No_Device then
    begin
      if not FFMPEG_GPU_Open_Device(AHw_Device_Type, '', dev, err) then
        begin
          DoStatus('%s %s device unavailable: %s',
            [Tag, FFMPEG_GPU_Device_Type_Name(AHw_Device_Type), err]);
          avcodec_free_context(@ctx);
          exit;
        end;
      { Ownership of dev moves into the context: assigning hw_device_ctx takes
        the reference, it must not be unreferenced here. }
      ctx^.hw_device_ctx := dev;
      FFMPEG_GPU_Bind_Format(ctx, AHw_Pix_Fmt);
      ctx^.get_format := Pointer(@FFMPEG_GPU_Get_Format);
    end;

  ApplyOptionsToContext(ctx, Codec_Param, Tag);
  r := avcodec_open2(ctx, codec, nil);
  if r < 0 then
    begin
      DoStatus('%s avcodec_open2(%s) failed: %s', [Tag, CodecName(codec), av_err2str(r)]);
      FFMPEG_GPU_Unbind_Format(ctx);
      avcodec_free_context(@ctx);
      exit;
    end;
  Result := ctx;
end;

{ Frame presentation time in seconds, or a negative value when the frame does
  not carry one. AV_NOPTS_VALUE must not be turned into "0 seconds". }
function FrameTimeOf(const frame: PAVFrame; const st: PAVStream): Double;
var
  ts: Int64;
begin
  Result := -1;
  if (frame = nil) or (st = nil) then
      exit;
  ts := frame^.best_effort_timestamp;
  if ts = AV_NOPTS_VALUE then
      ts := frame^.pts;
  if ts = AV_NOPTS_VALUE then
      exit;
  if av_q2d(st^.time_base) <= 0 then
      exit;
  Result := ts * av_q2d(st^.time_base);
end;

{--------------------------- convenience helpers ----------------------------}

function ExtractVideoAsPasH264(VideoSource_: TPascalString; dest: TCore_Stream): integer;
begin
  Result := ExtractVideoAsPasH264(VideoSource_, dest, FFMPEG_GPU_Default);
end;

function ExtractVideoAsPasH264(VideoSource_: TPascalString; dest: TCore_Stream; Use_GPU: Boolean): integer;
var
  ff: TFFMPEG_Reader;
  h: TH264Writer___;
  Raster: TMRaster;
  tk: TTimeTick;
begin
  Result := 0;
  DoStatus('FFMPEG open ', [VideoSource_.Text]);
  ff := nil;
  h := nil;
  Raster := nil;
  try
      try
          ff := TFFMPEG_Reader.Create(VideoSource_, Use_GPU);
      except
          on e: Exception do
            begin
              DoStatus('%s', [e.Message]);
              exit;
            end;
      end;
      DoStatus('create h264 stream %d*%d total: %d', [ff.Width, ff.Height, ff.CurrentStream_Total_Frame]);
      h := TH264Writer___.Create(ff.Width, ff.Height, ff.CurrentStream_Total_Frame, ff.CurrentStream_PerSecond_Frame, dest);
      Raster := TMRaster.Create;
      tk := GetTimeTick();
      while ff.ReadFrame(Raster, False) do
        begin
          h.WriteFrame(Raster);
          if GetTimeTick() - tk > 2000 then
            begin
              DoStatus('%s -> h264.stream progress %d/%d', [umlGetFileName(VideoSource_).Text, h.FrameCount, ff.CurrentStream_Total_Frame]);
              { Progress only; flushing mid-stream finalises the encoder. }
              tk := GetTimeTick();
            end;
        end;
      Result := h.FrameCount;
  finally
      { The old code leaked the reader, the writer and the raster whenever a
        later step raised; the finally block makes the ownership explicit. }
      if Raster <> nil then
          DisposeObject(Raster);
      if h <> nil then
          DisposeObject(h);
      if ff <> nil then
          DisposeObject(ff);
  end;
  DoStatus('done %s -> h264 stream.', [umlGetFileName(VideoSource_).Text]);
end;

function ExtractVideoAsPasH264(VideoSource_, DestH264: TPascalString): integer;
begin
  Result := ExtractVideoAsPasH264(VideoSource_, DestH264, FFMPEG_GPU_Default);
end;

function ExtractVideoAsPasH264(VideoSource_, DestH264: TPascalString; Use_GPU: Boolean): integer;
var
  ff: TFFMPEG_Reader;
  h: TH264Writer___;
  Raster: TMRaster;
  tk: TTimeTick;
begin
  Result := 0;
  DoStatus('FFMPEG open ', [VideoSource_.Text]);
  ff := nil;
  h := nil;
  Raster := nil;
  try
      try
          ff := TFFMPEG_Reader.Create(VideoSource_, Use_GPU);
      except
          on e: Exception do
            begin
              DoStatus('%s', [e.Message]);
              exit;
            end;
      end;
      DoStatus('create h264 stream %d*%d total: %d', [ff.Width, ff.Height, ff.CurrentStream_Total_Frame]);
      h := TH264Writer___.Create(ff.Width, ff.Height, ff.CurrentStream_Total_Frame, ff.CurrentStream_PerSecond_Frame, DestH264);
      Raster := TMRaster.Create;
      tk := GetTimeTick();
      while ff.ReadFrame(Raster, False) do
        begin
          h.WriteFrame(Raster);
          if GetTimeTick() - tk > 2000 then
            begin
              DoStatus('%s -> %s progress %d/%d', [umlGetFileName(VideoSource_).Text, umlGetFileName(DestH264).Text, h.FrameCount, ff.CurrentStream_Total_Frame]);
              { Progress only; flushing mid-stream finalises the encoder. }
              tk := GetTimeTick();
            end;
        end;
      Result := h.FrameCount;
  finally
      if Raster <> nil then
          DisposeObject(Raster);
      if h <> nil then
          DisposeObject(h);
      if ff <> nil then
          DisposeObject(ff);
  end;
  DoStatus('done %s -> %s', [umlGetFileName(VideoSource_).Text, umlGetFileName(DestH264).Text]);
end;

function ExtractVideoAsH264(VideoSource_: TPascalString; dest: TCore_Stream; Bitrate: int64): integer;
begin
  Result := ExtractVideoAsH264(VideoSource_, dest, Bitrate, FFMPEG_GPU_Default);
end;

function ExtractVideoAsH264(VideoSource_: TPascalString; dest: TCore_Stream; Bitrate: int64; Use_GPU: Boolean): integer;
var
  ff: TFFMPEG_Reader;
  h: TFFMPEG_Writer;
  Raster: TMRaster;
  tk: TTimeTick;
begin
  Result := 0;
  DoStatus('FFMPEG open ', [VideoSource_.Text]);
  ff := nil;
  h := nil;
  Raster := nil;
  try
      try
          ff := TFFMPEG_Reader.Create(VideoSource_, Use_GPU);
      except
          on e: Exception do
            begin
              DoStatus('%s', [e.Message]);
              exit;
            end;
      end;
      DoStatus('create h264 stream %d*%d total: %d', [ff.Width, ff.Height, ff.CurrentStream_Total_Frame]);
      h := TFFMPEG_Writer.Create(dest);
      h.GPU := Use_GPU;
      if not h.OpenH264Codec(ff.Width, ff.Height, ff.CurrentStream_PerSecond_FrameRound, Bitrate) then
        begin
          DoStatus('could not open the h264 encoder for %dx%d', [ff.Width, ff.Height]);
          exit;
        end;
      Raster := TMRaster.Create;
      tk := GetTimeTick();
      while ff.ReadFrame(Raster, False) do
        begin
          if h.EncodeRaster(Raster) then
              inc(Result);
          if GetTimeTick() - tk > 2000 then
            begin
              DoStatus('%s -> h264.stream progress %d/%d', [umlGetFileName(VideoSource_).Text, Result, ff.CurrentStream_Total_Frame]);
              { Do not flush here: avcodec flush is terminal for libx264. The
                old code flushed every two seconds, which was invisible on a
                fast machine but rejected every frame after the first flush on
                a slow one. The encoder is flushed once, after the loop. }
              tk := GetTimeTick();
            end;
        end;
      h.Flush;
  finally
      if Raster <> nil then
          DisposeObject(Raster);
      if h <> nil then
          DisposeObject(h);
      if ff <> nil then
          DisposeObject(ff);
  end;
  DoStatus('done %s -> h264 stream.', [umlGetFileName(VideoSource_).Text]);
end;

function ExtractVideoAsH264(VideoSource_: TPascalString; DestH264: TPascalString; Bitrate: int64): integer;
begin
  Result := ExtractVideoAsH264(VideoSource_, DestH264, Bitrate, FFMPEG_GPU_Default);
end;

function ExtractVideoAsH264(VideoSource_: TPascalString; DestH264: TPascalString; Bitrate: int64; Use_GPU: Boolean): integer;
var
  fs: TCore_FileStream;
begin
  Result := 0;
  fs := nil;
  try
      fs := TCore_FileStream.Create(DestH264, fmCreate);
      Result := ExtractVideoAsH264(VideoSource_, fs, Bitrate, Use_GPU);
  except
      on e: Exception do
        begin
          DoStatus('%s', [e.Message]);
          Result := 0;
        end;
  end;
  if fs <> nil then
      DisposeObject(fs);
end;

{------------------------------- TFFMPEG_Reader -----------------------------}

procedure TFFMPEG_Reader.Note_SWS_Source(const AFmt: TAVPixelFormat; const AW, AH: Integer);
begin
  FSWS_Src_Fmt := AFmt;
  FSWS_Src_Width := AW;
  FSWS_Src_Height := AH;
end;

{ The scaler is rebuilt whenever the incoming layout changes: with hardware
  decoding the decoder reports a software format until the first frame, then
  hands out device frames whose system memory mirror has a different (NV12 /
  P010) layout. }
function TFFMPEG_Reader.Ensure_SWS_For(const ASrc: PAVFrame): Boolean;
var
  fmt: TAVPixelFormat;
begin
  Result := False;
  if (ASrc = nil) or (Width <= 0) or (Height <= 0) then
      exit;
  fmt := TAVPixelFormat(ASrc^.format);
  if (FSWS_CTX <> nil) and (FSWS_Src_Fmt = fmt) and
    (FSWS_Src_Width = ASrc^.width) and (FSWS_Src_Height = ASrc^.height) then
      exit(True);

  if FSWS_CTX <> nil then
    begin
      sws_freeContext(FSWS_CTX);
      FSWS_CTX := nil;
    end;

  FSWS_CTX := sws_getContext(ASrc^.width, ASrc^.height, fmt,
    Width, Height, AV_PIX_FMT_BGRA,
    Integer(SWS_BILINEAR), nil, nil, nil);
  if FSWS_CTX = nil then
    begin
      DoStatus(Prefix_info + 'sws_getContext failed for format %d %dx%d',
        [Ord(fmt), ASrc^.width, ASrc^.height]);
      exit;
    end;
  Note_SWS_Source(fmt, ASrc^.width, ASrc^.height);
  Result := True;
end;

{ The frame the raster pipeline should read. Normally it is the decoder's own
  output; with hardware decoding it is the system memory mirror produced by
  av_hwframe_transfer_data(). nil means the transfer failed. }
function TFFMPEG_Reader.Source_Frame: PAVFrame;
begin
  { A device can be created and still refuse the frames themselves: a VM
    without a real GPU does exactly that, and FFmpeg then quietly decodes in
    software on the same context. The first frame decides what is reported,
    so GPU_Active never claims acceleration that is not happening. }
  if FGPU_Active and (not FGPU_Verified) and (FFrame <> nil) then
    begin
      FGPU_Verified := True;
      if (FGPU_Pix_Fmt <> AV_PIX_FMT_NONE) and
         (FFrame^.format <> Ord(FGPU_Pix_Fmt)) then
        begin
          FGPU_Active := False;
          FGPU_Backend := 'software';
          FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
          DoStatus(Prefix_info + 'the hardware decoder did not engage, decoding in software');
        end;
    end;
  Result := FFMPEG_GPU_Source_Frame(FFrame, FGPU_SW_Frame, FGPU_Pix_Fmt);
end;

{ Walks the decoder plans for this codec and returns the first context that
  really opens: a hwaccel device on the normal decoder, or a self contained
  named decoder (V4L2-M2M / MMAL / RKMPP) where the kernel provides one. }
function TFFMPEG_Reader.Open_Decoder_GPU(const codec: PAVCodec;
  const par: PAVCodecParameters; const Codec_Param: string;
  const Codec_ID: TAVCodecID): PAVCodecContext;
var
  plans: TFFMPEG_GPU_Decode_Plans;
  i: Integer;
  ctx: PAVCodecContext;
  dec: PAVCodec;
begin
  Result := nil;
  plans := FFMPEG_GPU_Decoder_Plans(codec, Codec_ID, CurrentPlatform, nil);
  for i := 0 to High(plans) do
    begin
      if plans[i].Named_Decoder <> '' then
        begin
          dec := avcodec_find_decoder_by_name(PAnsiChar(AnsiString(plans[i].Named_Decoder)));
          if dec = nil then
              continue;
          ctx := OpenDecoderContext(dec, par, Codec_Param,
            Prefix_info + 'gpu ' + plans[i].Named_Decoder);
          if ctx <> nil then
            begin
              FGPU_Active := True;
              FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
              FGPU_Device_Type := GPU_No_Device;
              FGPU_Backend := plans[i].Named_Decoder;
              FVideoCodec := dec;
              DoStatus(Prefix_info + 'hardware decoder %s opened', [plans[i].Named_Decoder]);
              exit(ctx);
            end;
        end
      else
        begin
          ctx := OpenDecoderContext(codec, par, Codec_Param,
            Prefix_info + 'gpu ' + FFMPEG_GPU_Device_Type_Name(plans[i].Device_Type),
            plans[i].Device_Type, plans[i].Pix_Fmt);
          if ctx <> nil then
            begin
              FGPU_Active := True;
              FGPU_Pix_Fmt := plans[i].Pix_Fmt;
              FGPU_Device_Type := plans[i].Device_Type;
              FGPU_Backend := FFMPEG_GPU_Device_Type_Name(plans[i].Device_Type);
              DoStatus(Prefix_info + 'hardware decoding through %s (%s)',
                [FGPU_Backend, FFMPEG_GPU_Vendor_Name(plans[i].Vendor)]);
              exit(ctx);
            end;
        end;
    end;
  DoStatus(Prefix_info + 'no hardware decoder could be opened, falling back to software');
end;

{ Transposes a hardware decode failure into the software path. The source is
  reopened with the switch forced off and the position is restored, so the
  caller keeps reading frames and never has to know a GPU was involved. }
function TFFMPEG_Reader.Degrade_To_Software(const ATarget: Double): Boolean;
var
  at: Double;
begin
  Result := False;
  if FIn_Degrade then
      exit;
  FIn_Degrade := True;
  try
      at := ATarget;
      if at < 0 then
          at := 0;
      DoStatus(Prefix_info + 'the %s decoder failed at %.3f s, reopening in software',
        [FGPU_Backend, at]);
      FGPU_Requested := False;
      FGPU_Active := False;
      FGPU_Backend := 'software';
      FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
      CloseVideo;
      OpenVideo(FVideoSource, False);
      if (FVideoCodecCtx = nil) or (FFormatCtx = nil) then
        begin
          DoStatus(Prefix_info + 'the software reopen failed; the source is unusable');
          exit;
        end;
      Result := True;
      Seek(at);
  finally
      FIn_Degrade := False;
  end;
end;

{ The one and only demux/decode loop. It never recurses, never spins on EOF,
  and only reports success when a frame was actually produced.
  The hardware fault tolerance sits on top of it: a decoder error that is not
  EAGAIN/EOF while a device was in use means the device gave up, and the whole
  read is retried on the software decoder from the same position. }
function TFFMPEG_Reader.InternalReadFrame(primary_output, second_output: TMRaster; RasterizationCopy_: Boolean): Boolean;
var
  hard: Boolean;
  at: Double;
begin
  Result := InternalReadFrame_Try(primary_output, second_output, RasterizationCopy_, hard);
  if (not Result) and hard and FGPU_Active and (not FIn_Degrade) then
    begin
      at := Current;
      if Degrade_To_Software(at) then
          Result := InternalReadFrame_Try(primary_output, second_output, RasterizationCopy_, hard);
    end;
end;

function TFFMPEG_Reader.InternalReadFrame_Try(primary_output, second_output: TMRaster; RasterizationCopy_: Boolean; out AHard_Error: Boolean): Boolean;
var
  R: Integer;
  got: Boolean;
  t: Double;
  src: PAVFrame;
begin
  Result := False;
  AHard_Error := False;
  if (FFormatCtx = nil) or (FVideoCodecCtx = nil) or (FFrame = nil) or (AVPacket_ptr = nil) then
      exit;

  got := False;
  { A frame that Seek's pre-roll already decoded is handed out here instead of
    being decoded again; without this the frame would be lost. }
  if FPending then
    begin
      FPending := False;
      got := True;
    end;
  try
      while not got do
        begin
          { End of the file is not the end of the stream. A decoder with
            reordering enabled (any file with B frames) still holds one or two
            frames when the demuxer reaches EOF; the old code returned False
            straight away and dropped them. Sending one nil packet asks the
            decoder to emit everything it has, once. }
          if FEof then
            begin
              if not FEof_Flushed then
                begin
                  FEof_Flushed := True;
                  R := avcodec_send_packet(FVideoCodecCtx, nil);
                  if (R < 0) and (R <> AVERROR_EOF) and (R <> AVERROR_EAGAIN) then
                      DoStatus(Prefix_info + 'flush at end of stream failed: %s', [av_err2str(R)]);
                end;
              R := avcodec_receive_frame(FVideoCodecCtx, FFrame);
              if R = 0 then
                  got := True
              else
                begin
                  // AVERROR_EOF means the decoder is empty: nothing more will
                  // ever come from this reader until it is reopened or seeked.
                  if (R <> AVERROR_EOF) and (R <> AVERROR_EAGAIN) then
                    begin
                      DoStatus(Prefix_info + 'receive_frame after flush: %s', [av_err2str(R)]);
                      AHard_Error := True;
                    end;
                  break;
                end;
            end
          else
            begin
              if av_read_frame(FFormatCtx, AVPacket_ptr) < 0 then
                begin
                  av_packet_unref(AVPacket_ptr);
                  FEof := True;
                  continue;
                end;
              try
                  if AVPacket_ptr^.stream_index = VideoStreamIndex then
                    begin
                      R := avcodec_send_packet(FVideoCodecCtx, AVPacket_ptr);
                      if R < 0 then
                          { A packet the decoder rejects is skipped; aborting the
                            whole stream because of one bad packet is worse. }
                          DoStatus(Prefix_info + 'send_packet failed, packet skipped: %s', [av_err2str(R)])
                      else
                        begin
                          while True do
                            begin
                              R := avcodec_receive_frame(FVideoCodecCtx, FFrame);
                              if R = 0 then
                                begin
                                  got := True;
                                  break;
                                end;
                              if R = AVERROR_EAGAIN then
                                  break; // needs more input
                              if R = AVERROR_EOF then
                                begin
                                  { The decoder is drained; there is nothing left
                                    to wait for. Never `continue` here - that was
                                    an endless loop in the old code. }
                                  FEof := True;
                                  break;
                                end;
                              DoStatus(Prefix_info + 'receive_frame failed: %s', [av_err2str(R)]);
                              AHard_Error := True;
                              break;
                            end;
                        end;
                    end;
              finally
                  av_packet_unref(AVPacket_ptr);
              end;
            end;
        end;
  except
      on e: Exception do
        begin
          DoStatus(Prefix_info + 'read loop exception: %s', [e.Message]);
          Result := False;
          exit;
        end;
  end;

  if not got then
      exit;

  AtomInc(Decoded_Memory_Size, Width * Height * 4);
  inc(Current_Frame);

  { Timing comes from the frame, not from the demuxed packet: with B-frames the
    packet pts of the packet that produced this frame is not its display time. }
  t := FrameTimeOf(FFrame, VideoStream);
  if t >= 0 then
      Current := t
  else
    begin
      { A raw elementary stream carries no timestamps at all. Leaving Current
        at zero made playback and Seek meaningless for those files, which is
        exactly the .h264 case the demos use for offline material. The frame
        counter and the frame rate give a monotonic timeline instead. }
      t := CurrentStream_PerSecond_Frame();
      if t > 0 then
          Current := Current_Frame / t;
    end;

  if (primary_output = nil) and (second_output = nil) then
    begin
      Result := True;
      exit;
    end;

  { With hardware decoding this downloads the device frame into system memory;
    otherwise it is simply FFrame. nil means the download failed. }
  src := Source_Frame;
  if src = nil then
    begin
      DoStatus(Prefix_info + 'could not map the decoded frame to system memory');
      exit;
    end;

  if not Ensure_SWS_For(src) then
      exit;

  if primary_output <> nil then
    begin
      if sws_scale(FSWS_CTX, av_frame_data_ptr(src), av_frame_line_ptr(src), 0, src^.height,
        av_frame_data_ptr(FFrameRGB), av_frame_line_ptr(FFrameRGB)) <> FFrameRGB^.height then
        begin
          DoStatus(Prefix_info + 'primary sws_scale produced a short frame');
          exit;
        end;
      if RasterizationCopy_ then
        begin
          primary_output.SetSize(Width, Height);
          CopyPtr(FFrameRGB^.data[0], @primary_output.Bits^[0], Width * Height * 4);
        end
      else
          primary_output.SetWorkMemory(FFrameRGB^.data[0], Width, Height);
    end;

  if second_output <> nil then
    begin
      if (FSecond_SWS_CTX <> nil) and (FSecond_FrameRGB <> nil) then
        begin
          if sws_scale(FSecond_SWS_CTX, av_frame_data_ptr(FFrameRGB), av_frame_line_ptr(FFrameRGB), 0, FFrameRGB^.height,
            av_frame_data_ptr(FSecond_FrameRGB), av_frame_line_ptr(FSecond_FrameRGB)) <> FSecond_FrameRGB^.height then
            begin
              DoStatus(Prefix_info + 'second sws_scale produced a short frame');
              exit;
            end;
          if RasterizationCopy_ then
            begin
              second_output.SetSize(Second_Width, Second_Height);
              // The old code copied from FFrameRGB here: wrong buffer, wrong size.
              CopyPtr(FSecond_FrameRGB^.data[0], @second_output.Bits^[0], Second_Width * Second_Height * 4);
            end
          else
              second_output.SetWorkMemory(FSecond_FrameRGB^.data[0], Second_Width, Second_Height);
        end
      else if primary_output <> nil then
          second_output.SetWorkMemory(primary_output);
    end;

  Result := True;
end;

constructor TFFMPEG_Reader.Create(const VideoSource_: TPascalString);
begin
  inherited Create;
  Prefix_info := VideoSource_;
  OpenVideo(VideoSource_);
end;

constructor TFFMPEG_Reader.Create(const VideoSource_: TPascalString; const Used_GPU_: Boolean);
begin
  inherited Create;
  Prefix_info := VideoSource_;
  OpenVideo(VideoSource_, Used_GPU_ or FFMPEG_GPU_Default);
end;

constructor TFFMPEG_Reader.Create(const VideoSource_: TPascalString; const Used_GPU_: Boolean; const Codec_Param: TPascalString);
begin
  inherited Create;
  Prefix_info := VideoSource_;
  OpenVideo(VideoSource_, True, Used_GPU_ or FFMPEG_GPU_Default, Codec_Param);
end;

constructor TFFMPEG_Reader.Create(const Prefix_Info_, VideoSource_: TPascalString; const Used_GPU_: Boolean; const Codec_Param: TPascalString);
begin
  inherited Create;
  Prefix_info := Prefix_Info_;
  OpenVideo(VideoSource_, True, Used_GPU_ or FFMPEG_GPU_Default, Codec_Param);
end;

constructor TFFMPEG_Reader.Create(const Prefix_Info_, VideoSource_: TPascalString; const RTSP_Used_TCP_, Used_GPU_: Boolean; const Codec_Param: TPascalString);
begin
  inherited Create;
  Prefix_info := Prefix_Info_;
  { Six seconds, the value this class has always used, now also reachable from
    the outside through IO_Timeout_MS.  It has to be set before OpenVideo, which
    is where the option dictionary is built. }
  FIO_Timeout_US := 6000000;
  OpenVideo(VideoSource_, RTSP_Used_TCP_, Used_GPU_, Codec_Param);
end;

function TFFMPEG_Reader.Get_IO_Timeout_MS: Integer;
begin
  Result := FIO_Timeout_US div 1000;
end;

{ Only the next open uses the new value: the option dictionary is passed to
  avformat_open_input when the source is opened, not kept by the format context. }
procedure TFFMPEG_Reader.Set_IO_Timeout_MS(const Value: Integer);
begin
  if Value < 0 then
      FIO_Timeout_US := 0
  else
      FIO_Timeout_US := Int64(Value) * 1000;
end;

destructor TFFMPEG_Reader.Destroy;
begin
  CloseVideo;
  inherited Destroy;
end;

class procedure TFFMPEG_Reader.PrintDecodec;
var
  opaque: Pointer;
  codec: PAVCodec;
begin
  opaque := nil;
  codec := av_codec_iterate(@opaque);
  while codec <> nil do
    begin
      if av_codec_is_decoder(codec) = 1 then
          DoStatus('ID[%d] Name[%s] %s', [integer(codec^.id), CodecName(codec), string(AnsiString(codec^.long_name))]);
      codec := av_codec_iterate(@opaque);
    end;
end;

procedure TFFMPEG_Reader.OpenVideo(const VideoSource_: TPascalString; RTSP_Used_TCP_, Used_GPU_: Boolean; const Codec_Param: TPascalString);
var
  AV_Options: PPAVDictionary;
  ctx: PAVCodecContext;
  tmp: Pointer;
  i, r: integer;
  av_st: PAVStream;
  par: PAVCodecParameters;
  url_buff: UTF8String;
  url_: PAnsiChar;
begin
  { Reopen must start from a clean object; the old code simply overwrote the
    pointers and leaked the previous file. }
  CloseVideo;

  FVideoSource := VideoSource_;
  { The switch is remembered so Seek()'s reopen keeps using (or not using)
    hardware decoding exactly as the caller asked. }
  FGPU_Requested := Used_GPU_;
  FGPU_Fallback_Done := False;
  FEof := False;
  FPending := False;
  FEof_Flushed := False;

  AV_Options := nil;
  { FFmpeg on Windows reads a char* path as UTF-8; BuildAnsiChar supplied the
    system code page, so every non ASCII path failed the wide-char conversion
    with EINVAL before the file was ever touched. }
  url_buff := UTF8String(VideoSource_.Text);
  url_ := PAnsiChar(url_buff);
  try
      tmp := TPascalString(IntToStr(FFMPEG_Reader_BufferSize)).BuildAnsiChar;
      av_dict_set(@AV_Options, 'buffer_size', tmp, 0);
      TPascalString.FreeAnsiChar(tmp);
      { Socket timeout.  Three names because the option was renamed across
        FFmpeg versions and a name the demuxer does not know is silently
        ignored, which is the worst possible failure here: the read just blocks
        for ever.  'stimeout' is the pre-6.0 RTSP name, 'timeout' the current
        one, and 'rw_timeout' the generic AVIO level one that also covers RTMP
        and plain UDP/TCP, so a dead link is reported no matter which protocol
        is in use.  Zero keeps the historical "wait for ever" behaviour. }
      if FIO_Timeout_US > 0 then
        begin
          tmp := TPascalString(IntToStr(FIO_Timeout_US)).BuildAnsiChar;
          av_dict_set(@AV_Options, 'stimeout', tmp, 0);
          av_dict_set(@AV_Options, 'timeout', tmp, 0);
          av_dict_set(@AV_Options, 'rw_timeout', tmp, 0);
          TPascalString.FreeAnsiChar(tmp);
        end;
      av_dict_set(@AV_Options, 'max_delay', '50000000', 0);
      av_dict_set(@AV_Options, 'thread_queue_size', '1024', 0);
      if RTSP_Used_TCP_ then
        begin
          av_dict_set(@AV_Options, 'rtsp_flags', '+prefer_tcp', 0);
          av_dict_set(@AV_Options, 'rtsp_transport', '+tcp', 0);
        end
      else
        begin
          av_dict_set(@AV_Options, 'rtsp_transport', 'udp', 0);
          av_dict_set(@AV_Options, 'min_port', '8000', 0);
          av_dict_set(@AV_Options, 'max_port', '20000', 0);
        end;

      r := avformat_open_input(@FFormatCtx, PAnsiChar(url_), nil, @AV_Options);
      { The option dictionary belongs to the caller; the old code never freed it
        and leaked every string on every open. }
      if AV_Options <> nil then
        begin
          av_dict_free(@AV_Options);
          AV_Options := nil;
        end;
      if r <> 0 then
        begin
          DoStatus(Prefix_info + 'could not open source %s: %s', [VideoSource_.Text, av_err2str(r)]);
          exit;
        end;

      if avformat_find_stream_info(FFormatCtx, nil) < 0 then
        begin
          DoStatus(Prefix_info + 'could not find stream information');
          exit;
        end;

      if IsConsole then
          av_dump_format(FFormatCtx, 0, PAnsiChar(url_), 0);

      VideoStreamIndex := -1;
      AudioStreamIndex := -1;
      VideoStream := nil;
      for i := 0 to FFormatCtx^.nb_streams - 1 do
        begin
          av_st := av_stream_get(FFormatCtx, i);
          if av_st = nil then
              continue;
          par := av_st^.codecpar;
          if par = nil then
              continue;
          if par^.codec_type = AVMEDIA_TYPE_VIDEO then
            begin
              if VideoStreamIndex < 0 then
                begin
                  VideoStreamIndex := i;
                  VideoStream := av_st;
                end;
            end
          else if par^.codec_type = AVMEDIA_TYPE_AUDIO then
            begin
              if AudioStreamIndex < 0 then
                  AudioStreamIndex := i;
            end;
        end;

      if VideoStreamIndex < 0 then
        begin
          DoStatus(Prefix_info + 'no video stream found');
          exit;
        end;

      par := VideoStream^.codecpar;
      FVideoCodec := avcodec_find_decoder(par^.codec_id);
      if FVideoCodec = nil then
        begin
          DoStatus(Prefix_info + 'unsupported codec id %d', [integer(par^.codec_id)]);
          exit;
        end;

      { One switch, every backend: Z.FFMPEG.GPU knows which device types this
        machine can create and which of them this decoder supports, on every
        platform (D3D11VA/DXVA2/CUDA/QSV on Windows, VA-API/CUDA/QSV on Linux,
        VideoToolbox on macOS, MediaCodec on Android, V4L2-M2M/MMAL/RKMPP by
        name on the Pi class of boards). Every candidate that fails is
        reported and the next one is tried; the software decoder is opened
        with a *fresh* context when none works, because reusing a context that
        already failed avcodec_open2() is undefined behaviour. }
      FGPU_Active := False;
      FGPU_Backend := 'software';
      FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
      FGPU_Device_Type := GPU_No_Device;
      FGPU_Verified := False;

      if Used_GPU_ then
        begin
          ctx := Open_Decoder_GPU(FVideoCodec, par, Codec_Param.Text, par^.codec_id);
          if ctx <> nil then
              FVideoCodecCtx := ctx;
        end;

      if FVideoCodecCtx = nil then
        begin
          ctx := OpenDecoderContext(FVideoCodec, par, Codec_Param.Text, Prefix_info);
          if ctx = nil then
            begin
              DoStatus(Prefix_info + 'could not open the decoder');
              exit;
            end;
          FVideoCodecCtx := ctx;
        end;

      Width := par^.width;
      Height := par^.height;
      if (Width <= 0) or (Height <= 0) then
        begin
          Width := FVideoCodecCtx^.width;
          Height := FVideoCodecCtx^.height;
        end;
      if (Width <= 0) or (Height <= 0) then
        begin
          DoStatus(Prefix_info + 'decoder reports an invalid frame size');
          exit;
        end;

      { Audio is only prepared so that callers can query the stream; the reader
        itself does not decode audio (same as before). }
      if AudioStreamIndex >= 0 then
        begin
          av_st := av_stream_get(FFormatCtx, AudioStreamIndex);
          if (av_st <> nil) and (av_st^.codecpar <> nil) then
            begin
              FAudioCodec := avcodec_find_decoder(av_st^.codecpar^.codec_id);
              if FAudioCodec <> nil then
                  FAudioCodecCtx := OpenDecoderContext(FAudioCodec, av_st^.codecpar, '', Prefix_info + 'audio')
              else
                  DoStatus(Prefix_info + 'audio decoder not found');
            end;
        end;

      Second_Width := 0;
      Second_Height := 0;

      FFrame := av_frame_alloc();
      if FFrame = nil then
        begin
          DoStatus(Prefix_info + 'av_frame_alloc failed');
          exit;
        end;

      if not AllocBGRAFrame(Width, Height, FFrameRGB, FFrameRGB_buffer) then
        begin
          DoStatus(Prefix_info + 'could not allocate the BGRA frame');
          exit;
        end;

      { The scaler is only a hint here: Ensure_SWS_For() rebuilds it from the
        first frame actually decoded, which is the only reliable source of
        format and geometry once hardware decoding is involved. A failure to
        create it at this point is therefore not fatal. }
      FSWS_CTX := sws_getContext(FVideoCodecCtx^.width, FVideoCodecCtx^.height,
        FVideoCodecCtx^.pix_fmt,
        Width, Height, AV_PIX_FMT_BGRA,
        Integer(SWS_BILINEAR), nil, nil, nil);
      if FSWS_CTX <> nil then
          Note_SWS_Source(FVideoCodecCtx^.pix_fmt, FVideoCodecCtx^.width, FVideoCodecCtx^.height);

      AVPacket_ptr := av_packet_alloc();
      if AVPacket_ptr = nil then
        begin
          DoStatus(Prefix_info + 'av_packet_alloc failed');
          exit;
        end;

      Current := 0;
      Current_Frame := 0;
      Decoded_Memory_Size := 0;
  finally
      { url_buff is a managed local, released by the compiler. }
  end;
end;

procedure TFFMPEG_Reader.OpenVideo(const VideoSource_: TPascalString; Used_GPU_: Boolean);
begin
  OpenVideo(VideoSource_, True, Used_GPU_, '');
end;

procedure TFFMPEG_Reader.OpenVideo(const VideoSource_: TPascalString);
begin
  OpenVideo(VideoSource_, True);
end;

procedure TFFMPEG_Reader.CloseVideo;
begin  if AVPacket_ptr <> nil then
      av_packet_free(@AVPacket_ptr);

  // Decoder contexts are owned by this object in 9.0, not by the stream.
  if FVideoCodecCtx <> nil then
    begin
      { Drop the get_format binding before the context dies, otherwise the
        registry would keep a stale pointer and a later context allocated at
        the same address could inherit the wrong pixel format. }
      if FGPU_Pix_Fmt <> AV_PIX_FMT_NONE then
          FFMPEG_GPU_Unbind_Format(FVideoCodecCtx);
      avcodec_free_context(@FVideoCodecCtx);
    end;
  if FAudioCodecCtx <> nil then
      avcodec_free_context(@FAudioCodecCtx);

  { The system memory mirror used by hardware decoding. }
  if FGPU_SW_Frame <> nil then
    begin
      av_frame_free(@FGPU_SW_Frame);
      FGPU_SW_Frame := nil;
    end;

  if FSWS_CTX <> nil then
      sws_freeContext(FSWS_CTX);

  if FFrameRGB_buffer <> nil then
      av_freep(@FFrameRGB_buffer);


  if FFrameRGB <> nil then
      av_frame_free(@FFrameRGB);
  if FFrame <> nil then
      av_frame_free(@FFrame);

  // transform second FFrame
  if FSecond_SWS_CTX <> nil then
      sws_freeContext(FSecond_SWS_CTX);
  if FSecond_FrameRGB_buffer <> nil then
      av_freep(@FSecond_FrameRGB_buffer);
  if FSecond_FrameRGB <> nil then
      av_frame_free(@FSecond_FrameRGB);

  if FFormatCtx <> nil then
      avformat_close_input(@FFormatCtx);

  FFormatCtx := nil;
  FVideoCodecCtx := nil;
  FAudioCodecCtx := nil;
  FVideoCodec := nil;
  FAudioCodec := nil;
  FFrame := nil;
  AVPacket_ptr := nil;
  FFrameRGB := nil;
  FFrameRGB_buffer := nil;
  FSWS_CTX := nil;
  FSecond_FrameRGB_buffer := nil;
  FSecond_FrameRGB := nil;
  FSecond_SWS_CTX := nil;
  Second_Width := 0;
  Second_Height := 0;
  VideoStream := nil;
  VideoStreamIndex := -1;
  AudioStreamIndex := -1;
  FEof := False;
  FPending := False;
  FEof_Flushed := False;
  Decoded_Memory_Size := 0;
  FGPU_Active := False;
  FGPU_Backend := 'software';
  FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
  FGPU_Device_Type := GPU_No_Device;
  FGPU_Verified := False;
  FSWS_Src_Fmt := AV_PIX_FMT_NONE;
  FSWS_Src_Width := 0;
  FSWS_Src_Height := 0;
end;

procedure TFFMPEG_Reader.ResetFit(NewWidth, NewHeight: integer);
var
  R: TRectV2;
begin
  if FVideoCodecCtx = nil then
      exit;

  if FSWS_CTX <> nil then
      sws_freeContext(FSWS_CTX);
  FSWS_CTX := nil;
  { Force a rebuild from the next decoded frame: its format and geometry are
    the only reliable source once hardware decoding is in play. }
  FSWS_Src_Fmt := AV_PIX_FMT_NONE;
  FSWS_Src_Width := 0;
  FSWS_Src_Height := 0;
  if FFrameRGB_buffer <> nil then
      av_freep(@FFrameRGB_buffer);
  if FFrameRGB <> nil then
      av_frame_free(@FFrameRGB);
  FFrameRGB := nil;

  R := FitRect(FVideoCodecCtx^.width, FVideoCodecCtx^.height, RectV2(0, 0, NewWidth, NewHeight));
  Width := RoundWidth(R);
  Height := RoundHeight(R);
  if (Width <= 0) or (Height <= 0) then
      exit;

  if not AllocBGRAFrame(Width, Height, FFrameRGB, FFrameRGB_buffer) then
    begin
      DoStatus(Prefix_info + 'could not allocate the BGRA frame for %dx%d', [Width, Height]);
      exit;
    end;

  FSWS_CTX := sws_getContext(FVideoCodecCtx^.width, FVideoCodecCtx^.height,
    FVideoCodecCtx^.pix_fmt,
    Width, Height, AV_PIX_FMT_BGRA,
    Integer(SWS_BILINEAR), nil, nil, nil);
  if FSWS_CTX = nil then
      DoStatus(Prefix_info + 'sws_getContext failed in ResetFit');
end;

procedure TFFMPEG_Reader.Reset_Fit_Second_Raster(New_Second_Width, New_Second_Height: integer);
var
  R: TRectV2;
begin
  if FFrameRGB = nil then
      exit;

  if FSecond_SWS_CTX <> nil then
      sws_freeContext(FSecond_SWS_CTX);
  FSecond_SWS_CTX := nil;
  if FSecond_FrameRGB_buffer <> nil then
      av_freep(@FSecond_FrameRGB_buffer);
  if FSecond_FrameRGB <> nil then
      av_frame_free(@FSecond_FrameRGB);
  FSecond_FrameRGB := nil;

  R := FitRect(Width, Height, RectV2(0, 0, New_Second_Width, New_Second_Height));
  Second_Width := RoundWidth(R);
  Second_Height := RoundHeight(R);
  if (Second_Width <= 0) or (Second_Height <= 0) then
      exit;

  if not AllocBGRAFrame(Second_Width, Second_Height, FSecond_FrameRGB, FSecond_FrameRGB_buffer) then
    begin
      DoStatus(Prefix_info + 'could not allocate the second BGRA frame for %dx%d', [Second_Width, Second_Height]);
      exit;
    end;

  FSecond_SWS_CTX := sws_getContext(Width, Height, AV_PIX_FMT_BGRA,
    Second_Width, Second_Height, AV_PIX_FMT_BGRA,
    Integer(SWS_BILINEAR), nil, nil, nil);
  if FSecond_SWS_CTX = nil then
      DoStatus(Prefix_info + 'sws_getContext failed in Reset_Fit_Second_Raster');
end;

function TFFMPEG_Reader.NextFrame(): Boolean;
begin
  try
      Result := InternalReadFrame(nil, nil, False);
  except
      Result := False;
  end;
end;

function TFFMPEG_Reader.ReadFrame(primary_output: TMRaster; RasterizationCopy_: Boolean): Boolean;
begin
  try
      Result := InternalReadFrame(primary_output, nil, RasterizationCopy_);
  except
      Result := False;
  end;
end;

function TFFMPEG_Reader.ReadFrame(primary_output, second_output: TMRaster; RasterizationCopy_: Boolean): Boolean;
begin
  try
      Result := InternalReadFrame(primary_output, second_output, RasterizationCopy_);
  except
      Result := False;
  end;
end;

procedure TFFMPEG_Reader.Seek(second: Double);
var
  ts: Int64;
  r, guard: Integer;
  seekable: Boolean;
begin
  if FFormatCtx = nil then
      exit;

  if second <= 0 then
    begin
      { Position zero is reached by reopening: it also resets the decoder state
        and the packet queue, which a plain seek cannot promise for every
        container. }
      CloseVideo;
      OpenVideo(FVideoSource, FGPU_Requested);
      exit;
    end;

  if (VideoStream = nil) or (av_q2d(VideoStream^.time_base) <= 0) then
      exit;
  ts := Round(second / av_q2d(VideoStream^.time_base));
  { AVSEEK_FLAG_BACKWARD lands on the last keyframe at or before the request,
    so decoding can start immediately; AVSEEK_FLAG_ANY could pick a P frame
    that no decoder can start from. }
  r := av_seek_frame(FFormatCtx, VideoStreamIndex, ts, AVSEEK_FLAG_BACKWARD);
  seekable := r >= 0;
  if not seekable then
    begin
      { A raw .h264/.h265 elementary stream has no index, and a live source is
        not rewindable at all. For a local file reopening is the honest way to
        move backwards: it restarts at the first packet and the pre-roll below
        decodes forward to the target. Reporting a failure and leaving the
        reader mid-stream, as the old code did, silently leaves the caller
        believing it is at `second`. }
      if not FileExists(FVideoSource.Text) then
        begin
          DoStatus(Prefix_info + 'seek to %.3f s: the source is live and cannot be rewound', [second]);
          exit;
        end;
      DoStatus(Prefix_info + 'seek to %.3f s: no index in this source (%s), rewinding by reopen',
        [second, av_err2str(r)]);
      CloseVideo;
      OpenVideo(FVideoSource, FGPU_Requested);
      if (FFormatCtx = nil) or (FVideoCodecCtx = nil) then
        begin
          DoStatus(Prefix_info + 'rewind for seek failed');
          exit;
        end;
      Current := 0;
      Current_Frame := 0;
    end
  else
    begin
      { Frames already inside the decoder belong to the old position. }
      avcodec_flush_buffers(FVideoCodecCtx);
      if FAudioCodecCtx <> nil then
          avcodec_flush_buffers(FAudioCodecCtx);
      if AVPacket_ptr <> nil then
          av_packet_unref(AVPacket_ptr);
      Current := second;
      Current_Frame := Round(second * CurrentStream_PerSecond_Frame());
    end;

  FEof := False;
  FEof_Flushed := False;
  FPending := False;

  { A seek lands on a keyframe, which may be well before the requested time;
    returning that frame would make every seek look "one GOP off". The frames
    that precede the target are decoded and dropped here, and the first frame
    at or after it is kept for the next read call, so nothing is lost. The
    guard keeps a damaged file from looping here forever. }
  guard := Round(second * CurrentStream_PerSecond_Frame() * 2) + 300;
  while guard > 0 do
    begin
      dec(guard);
      if not InternalReadFrame(nil, nil, False) then
          break;
      if Current + 0.0001 >= second then
        begin
          FPending := True;
          break;
        end;
    end;
  if FPending then
      Current_Frame := Round(Current * CurrentStream_PerSecond_Frame());
end;

function TFFMPEG_Reader.Total: Double;
begin
  if (FFormatCtx = nil) or (FFormatCtx^.duration = AV_NOPTS_VALUE) then
      Result := 0
  else
      Result := umlMax(FFormatCtx^.duration / AV_TIME_BASE, 0);
end;

function TFFMPEG_Reader.CurrentStream_Total_Frame: int64;
var
  d: Double;
  psf: Double;
begin
  Result := 0;
  if VideoStream = nil then
      exit;
  Result := VideoStream^.nb_frames;
  if Result > 0 then
      exit;
  { nb_frames is 0 for most container types; duration and frame rate give a
    usable estimate instead of reporting "unknown". }
  psf := CurrentStream_PerSecond_Frame();
  if VideoStream^.duration <> AV_NOPTS_VALUE then
      d := VideoStream^.duration * av_q2d(VideoStream^.time_base)
  else
      d := Total;
  if (d > 0) and (psf > 0) then
      Result := Round(d * psf);
end;

function TFFMPEG_Reader.CurrentStream_PerSecond_Frame(): Double;
var
  r: Double;
begin
  Result := 0;
  if VideoStream = nil then
      exit;
  if (VideoStream^.r_frame_rate.num > 0) and (VideoStream^.r_frame_rate.den > 0) then
      r := VideoStream^.r_frame_rate.num / VideoStream^.r_frame_rate.den
  else
      r := 0;
  { VFR streams report r_frame_rate as a "max" value, sometimes 1/1000. The
    average rate is the better answer when the nominal one is implausible. }
  if (r <= 0) or (r > 1000) then
    begin
      if (VideoStream^.avg_frame_rate.num > 0) and (VideoStream^.avg_frame_rate.den > 0) then
          r := VideoStream^.avg_frame_rate.num / VideoStream^.avg_frame_rate.den;
    end
  else
    begin
      { A raw H.264 elementary stream is parsed as two fields per frame, so the
        demuxer reports r_frame_rate at twice the real rate (50 for 25 fps).
        With no container timestamps there is nothing to verify it against,
        and playback driven by this value runs at double speed. The average
        rate measured over the whole stream is the truth in that case. }
      if (VideoStream^.duration = AV_NOPTS_VALUE) and (VideoStream^.nb_frames <= 0) and
        (VideoStream^.avg_frame_rate.num > 0) and (VideoStream^.avg_frame_rate.den > 0) then
        begin
          if (VideoStream^.avg_frame_rate.num / VideoStream^.avg_frame_rate.den) * 1.5 < r then
              r := VideoStream^.avg_frame_rate.num / VideoStream^.avg_frame_rate.den;
        end;
    end;
  Result := umlMax(r, 0);
end;

function TFFMPEG_Reader.CurrentStream_PerSecond_FrameRound(): integer;
begin
  Result := Round(CurrentStream_PerSecond_Frame());
end;

{---------------------- TFFMPEG_VideoStreamReader ---------------------------}

procedure TFFMPEG_VideoStreamReader.Set_Serialized_Tool(const Value: TRasterSerialized);
begin
  Critical.Lock;
  FSerialized_Tool := Value;
  Critical.UnLock;
end;

procedure TFFMPEG_VideoStreamReader.Set_Auto_Write_Serialized(const Value: Boolean);
begin
  Critical.Lock;
  FAuto_Write_Serialized := Value;
  Critical.UnLock;
end;

procedure TFFMPEG_VideoStreamReader.DoWrite_Buffer_Before(var p: Pointer; var siz: NativeUInt);
begin
  if assigned(OnWrite_Buffer_Before) then
      OnWrite_Buffer_Before(Self, p, siz);
end;

procedure TFFMPEG_VideoStreamReader.DoVideo_Build_New_Raster(Raster: TMRaster; var Save_To_Pool: Boolean);
begin
  if assigned(OnVideo_Build_New_Raster) then
      OnVideo_Build_New_Raster(Self, Raster, Save_To_Pool);
end;

procedure TFFMPEG_VideoStreamReader.DoWrite_Buffer_After(p: Pointer; siz: NativeUInt; Decoded_Num: integer);
begin
  if assigned(OnWrite_Buffer_After) then
      OnWrite_Buffer_After(Self, p, siz, Decoded_Num);
end;

procedure TFFMPEG_VideoStreamReader.InternalOpenDecodec(const codec: PAVCodec; const Codec_Param: U_String);
var
  plans: TFFMPEG_GPU_Decode_Plans;
  i: Integer;
  ctx: PAVCodecContext;
  dec: PAVCodec;
  opened: Boolean;
begin
  { Opening a decoder twice without closing it leaked the previous context,
    parser, packet and frame. }
  CloseCodec;

  FVideoCodec := codec;
  Last_Codec_Param := Codec_Param;
  FEof := False;
  FMJPEG_Stream := (FVideoCodec <> nil) and (FVideoCodec^.id = AV_CODEC_ID_MJPEG);

  if FVideoCodec = nil then
    begin
      DoStatus('no decoder found');
      exit;
    end;

  FAVParser := av_parser_init(FVideoCodec^.id);
  if not assigned(FAVParser) then
    begin
      DoStatus('parser not found for %s', [CodecName(FVideoCodec)]);
      exit;
    end;

  { Same single switch as the file reader: every hardware backend this
    machine can run, in the order Z.FFMPEG.GPU ranked them, then software. }
  FGPU_Active := False;
  FGPU_Backend := 'software';
  FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
  FGPU_Verified := False;
  ctx := nil;
  if FGPU_Requested then
    begin
      plans := FFMPEG_GPU_Decoder_Plans(FVideoCodec, FVideoCodec^.id, CurrentPlatform, nil);
      opened := False;
      for i := 0 to High(plans) do
        begin
          if plans[i].Named_Decoder <> '' then
            begin
              dec := avcodec_find_decoder_by_name(PAnsiChar(AnsiString(plans[i].Named_Decoder)));
              if dec = nil then
                  continue;
              ctx := OpenDecoderContext(dec, nil, Codec_Param.Text, 'stream ' + plans[i].Named_Decoder);
              if ctx <> nil then
                begin
                  FVideoCodec := dec;
                  FGPU_Active := True;
                  FGPU_Backend := plans[i].Named_Decoder;
                  opened := True;
                  break;
                end;
            end
          else
            begin
              ctx := OpenDecoderContext(FVideoCodec, nil, Codec_Param.Text,
                'stream ' + FFMPEG_GPU_Device_Type_Name(plans[i].Device_Type),
                plans[i].Device_Type, plans[i].Pix_Fmt);
              if ctx <> nil then
                begin
                  FGPU_Active := True;
                  FGPU_Pix_Fmt := plans[i].Pix_Fmt;
                  FGPU_Backend := FFMPEG_GPU_Device_Type_Name(plans[i].Device_Type);
                  opened := True;
                  break;
                end;
            end;
        end;
      if opened then
          DoStatus('stream decoder: hardware decoding through %s', [FGPU_Backend])
      else
          DoStatus('stream decoder: no hardware decoder opened, falling back to software');
    end;
  if ctx = nil then
      ctx := OpenDecoderContext(FVideoCodec, nil, Codec_Param.Text, 'stream');
  FVideoCodecCtx := ctx;
  if FVideoCodecCtx = nil then
    begin
      DoStatus('could not open the stream decoder');
      exit;
    end;

  FAVPacket_ptr := av_packet_alloc();
  FFrame := av_frame_alloc();
  if (FAVPacket_ptr = nil) or (FFrame = nil) then
    begin
      DoStatus('could not allocate packet/frame');
      CloseCodec;
    end;
end;

constructor TFFMPEG_VideoStreamReader.Create;
begin
  inherited Create;
  FVideoCodecCtx := nil;
  FVideoCodec := nil;
  FAVParser := nil;
  FAVPacket_ptr := nil;
  FFrame := nil;
  FFrameRGB := nil;
  FFrameRGB_buffer := nil;
  FSWS_CTX := nil;
  FEof := False;
  FGPU_Requested := FFMPEG_GPU_Default;
  FGPU_Active := False;
  FGPU_Backend := 'software';
  FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
  FGPU_SW_Frame := nil;
  FGPU_Verified := False;
  FSWS_Src_Fmt := AV_PIX_FMT_NONE;

  FSwapBuff := TMS64.CustomCreate(128 * 1024);
  FSerialized_Tool := nil;
  FAuto_Write_Serialized := False;
  FVideoRasterPool := TMR_List.Create;
  FMJPEG_Stream := False;

  Critical := TCritical.Create(ClassName + '.Critical');
  Decoded_Memory_Size := 0;
  Last_Codec_Param := '';
  OnWrite_Buffer_Before := nil;
  OnVideo_Build_New_Raster := nil;
  OnWrite_Buffer_After := nil;
end;

destructor TFFMPEG_VideoStreamReader.Destroy;
begin
  CloseCodec();
  disposeObject(FSwapBuff);

  ClearVideoPool();
  disposeObject(FVideoRasterPool);
  disposeObject(Critical);
  inherited Destroy;
end;

class procedure TFFMPEG_VideoStreamReader.PrintDecodec;
var
  opaque: Pointer;
  codec: PAVCodec;
begin
  opaque := nil;
  codec := av_codec_iterate(@opaque);
  while codec <> nil do
    begin
      if av_codec_is_decoder(codec) = 1 then
          DoStatus('ID[%d] Name[%s] %s', [integer(codec^.id), CodecName(codec), string(AnsiString(codec^.long_name))]);
      codec := av_codec_iterate(@opaque);
    end;
end;

procedure TFFMPEG_VideoStreamReader.OpenDecodec(const codec_name: U_String);
begin
  OpenDecodec(codec_name, '');
end;

procedure TFFMPEG_VideoStreamReader.OpenDecodec(const codec_name, Codec_Param: U_String);
var
  tmp: Pointer;
  codec: PAVCodec;
begin
  tmp := codec_name.BuildAnsiChar();
  codec := avcodec_find_decoder_by_name(tmp);
  U_String.FreeAnsiChar(tmp);

  if codec = nil then
    begin
      DoStatus('no decoder found: %s', [codec_name.Text]);
      exit;
    end;

  InternalOpenDecodec(codec, Codec_Param);
end;

procedure TFFMPEG_VideoStreamReader.OpenDecodec(const codec_id: TAVCodecID);
begin
  InternalOpenDecodec(avcodec_find_decoder(codec_id), '');
end;

procedure TFFMPEG_VideoStreamReader.OpenDecodec(const codec_id: TAVCodecID; const Codec_Param: U_String);
begin
  InternalOpenDecodec(avcodec_find_decoder(codec_id), Codec_Param);
end;

procedure TFFMPEG_VideoStreamReader.OpenDecodec();
begin
  OpenDecodec(AV_CODEC_ID_H264);
end;

procedure TFFMPEG_VideoStreamReader.OpenH265Decodec();
begin
  OpenDecodec(AV_CODEC_ID_H265);
end;

procedure TFFMPEG_VideoStreamReader.OpenH264Decodec();
begin
  OpenDecodec(AV_CODEC_ID_H264);
end;

procedure TFFMPEG_VideoStreamReader.OpenMJPEGDecodec();
begin
  OpenDecodec(AV_CODEC_ID_MJPEG);
end;

procedure TFFMPEG_VideoStreamReader.CloseCodec;
begin
  Critical.Lock;
  try
      if FAVParser <> nil then
        begin
          av_parser_close(FAVParser);
          FAVParser := nil;
        end;
      if FVideoCodecCtx <> nil then
        begin
          if FGPU_Pix_Fmt <> AV_PIX_FMT_NONE then
              FFMPEG_GPU_Unbind_Format(FVideoCodecCtx);
          avcodec_free_context(@FVideoCodecCtx);
        end;
      if FGPU_SW_Frame <> nil then
        begin
          av_frame_free(@FGPU_SW_Frame);
          FGPU_SW_Frame := nil;
        end;
      if FFrame <> nil then
          av_frame_free(@FFrame);
      if FAVPacket_ptr <> nil then
          av_packet_free(@FAVPacket_ptr);
      if FSWS_CTX <> nil then
        begin
          sws_freeContext(FSWS_CTX);
          FSWS_CTX := nil;
        end;
      if FFrameRGB_buffer <> nil then
          av_freep(@FFrameRGB_buffer);
      if FFrameRGB <> nil then
          av_frame_free(@FFrameRGB);
      FVideoCodecCtx := nil;
      FVideoCodec := nil;
      FAVParser := nil;
      FAVPacket_ptr := nil;
      FFrame := nil;
      FFrameRGB := nil;
      FFrameRGB_buffer := nil;
      FSWS_CTX := nil;
      FEof := False;
      FGPU_Active := False;
      FGPU_Backend := 'software';
      FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
      FGPU_Verified := False;
      FSWS_Src_Fmt := AV_PIX_FMT_NONE;
      FSwapBuff.Clear;
  finally
      Critical.UnLock;
  end;
end;

{ Converts one decoded frame into a BGRA raster and hands it to the pool. The
  scaler is rebuilt whenever the frame geometry changes, so a stream that
  changes resolution mid-flight is handled.

  With hardware decoding the input is the system memory mirror produced by
  Source_Frame(); the scaler is also rebuilt when that mirror's format changes,
  which is what happens between the first software-looking frame and the first
  real device frame. }
function TFFMPEG_VideoStreamReader.Source_Frame: PAVFrame;
begin
  { Same honesty rule as TFFMPEG_Reader: the first frame decides whether the
    hardware decoder really engaged, a created device is not enough. }
  if FGPU_Active and (not FGPU_Verified) and (FFrame <> nil) then
    begin
      FGPU_Verified := True;
      if (FGPU_Pix_Fmt <> AV_PIX_FMT_NONE) and
         (FFrame^.format <> Ord(FGPU_Pix_Fmt)) then
        begin
          FGPU_Active := False;
          FGPU_Backend := 'software';
          FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
          DoStatus('stream decoder: the hardware decoder did not engage, decoding in software');
        end;
    end;
  Result := FFMPEG_GPU_Source_Frame(FFrame, FGPU_SW_Frame, FGPU_Pix_Fmt);
end;

function TFFMPEG_VideoStreamReader.DecodeFrameToPool: Boolean;
var
  vr: TMRaster;
  Save_To_Pool: Boolean;
  r: Integer;
  i: Integer;
  src: PAVFrame;
  fmt: TAVPixelFormat;
begin
  Result := False;
  if (FFrame = nil) or (FFrame^.width <= 0) or (FFrame^.height <= 0) then
      exit;

  src := Source_Frame;
  if src = nil then
    begin
      DoStatus('could not map the decoded frame to system memory');
      exit;
    end;
  fmt := TAVPixelFormat(src^.format);

  if (FSWS_CTX = nil) or (FFrameRGB = nil) or (FFrameRGB^.width <> src^.width) or
    (FFrameRGB^.height <> src^.height) or (FSWS_Src_Fmt <> fmt) then
    begin
      if FSWS_CTX <> nil then
        begin
          sws_freeContext(FSWS_CTX);
          FSWS_CTX := nil;
        end;
      if FFrameRGB_buffer <> nil then
          av_freep(@FFrameRGB_buffer);
      if FFrameRGB <> nil then
          av_frame_free(@FFrameRGB);
      if not AllocBGRAFrame(src^.width, src^.height, FFrameRGB, FFrameRGB_buffer) then
        begin
          DoStatus('could not allocate the BGRA frame for %dx%d', [src^.width, src^.height]);
          exit;
        end;
      FSWS_CTX := sws_getContext(src^.width, src^.height, fmt,
        src^.width, src^.height, AV_PIX_FMT_BGRA,
        Integer(SWS_BILINEAR), nil, nil, nil);
      if FSWS_CTX = nil then
        begin
          DoStatus('sws_getContext failed for a %dx%d frame', [src^.width, src^.height]);
          exit;
        end;
      FSWS_Src_Fmt := fmt;
    end;

  r := sws_scale(FSWS_CTX, av_frame_data_ptr(src), av_frame_line_ptr(src), 0, src^.height,
    av_frame_data_ptr(FFrameRGB), av_frame_line_ptr(FFrameRGB));
  if r <> FFrameRGB^.height then
    begin
      DoStatus('sws_scale produced %d of %d lines', [r, FFrameRGB^.height]);
      exit;
    end;

  vr := NewRaster();
  vr.SetSize(FFrameRGB^.width, FFrameRGB^.height);
  { CopyRColor() assumes the source is tightly packed, but av_image_alloc
    rounds the line stride up for alignment: a 1366 px frame gets 5464 bytes
    requested and 5472 delivered. Copying width*height pixels straight out of
    that buffer mixes rows from the padding and, on the last rows, reads
    past the picture. Copy row by row through the real stride instead. }
  if FFrameRGB^.linesize[0] = FFrameRGB^.width * 4 then
      CopyRColor(FFrameRGB^.data[0]^, vr.Bits^[0], FFrameRGB^.width * FFrameRGB^.height)
  else
    for i := 0 to FFrameRGB^.height - 1 do
        CopyRColor((PByte(FFrameRGB^.data[0]) + NativeInt(i) * FFrameRGB^.linesize[0])^,
        (PByte(vr.Bits) + NativeInt(i) * NativeInt(vr.Width) * 4)^, FFrameRGB^.width);

  Save_To_Pool := True;
  DoVideo_Build_New_Raster(vr, Save_To_Pool);

  AtomInc(Decoded_Memory_Size, vr.MemorySize);

  if Save_To_Pool then
    begin
      FVideoRasterPool.Add(vr);
      if FAuto_Write_Serialized and (FSerialized_Tool <> nil) then
          vr.SerializedAndRecycleMemory(FSerialized_Tool);
    end;

  Result := True;
end;

{ Sends the packet the parser produced and collects every frame it can give. }
function TFFMPEG_VideoStreamReader.DecodeParsedPacket: integer;
var
  r: Integer;

  { A live stream cannot be reopened at a position, but it can be reopened at
    all: the decoder is recreated in software and the parser state is dropped,
    so decoding resumes from the next keyframe instead of ending the stream. }
  function Degrade: Boolean;
  begin
    Result := False;
    if not FGPU_Active then
        exit;
    DoStatus('stream decoder: %s failed, switching to software', [FGPU_Backend]);
    FGPU_Active := False;
    FGPU_Backend := 'software';
    FGPU_Pix_Fmt := AV_PIX_FMT_NONE;
    FGPU_Verified := False;
    FGPU_Requested := False;
    CloseCodec;
    if FVideoCodec <> nil then
        InternalOpenDecodec(FVideoCodec, Last_Codec_Param);
    Result := FVideoCodecCtx <> nil;
  end;

begin
  Result := 0;
  if FVideoCodecCtx = nil then
      exit;
  r := avcodec_send_packet(FVideoCodecCtx, FAVPacket_ptr);
  if r < 0 then
    begin
      DoStatus('send_packet failed: %s', [av_err2str(r)]);
      if not Degrade then
          exit;
      r := avcodec_send_packet(FVideoCodecCtx, FAVPacket_ptr);
      if r < 0 then
        begin
          DoStatus('send_packet failed again after the software reopen: %s', [av_err2str(r)]);
          exit;
        end;
    end;
  while True do
    begin
      r := avcodec_receive_frame(FVideoCodecCtx, FFrame);
      if r = AVERROR_EAGAIN then
          break;
      if r = AVERROR_EOF then
        begin
          FEof := True;
          break;
        end;
      if r < 0 then
        begin
          DoStatus('receive_frame failed: %s', [av_err2str(r)]);
          Degrade;
          break;
        end;
      if DecodeFrameToPool then
          inc(Result);
    end;
end;

{ Decodes the whole JPEGs already accumulated in FSwapBuff.

  Called with Critical held. Produces one raster per complete SOI..EOI
  sequence and leaves a still-arriving tail in the buffer, so a caller that
  writes half a JPEG and then the rest works exactly as before. }
function TFFMPEG_VideoStreamReader.WriteBuffer_MJPEG: integer;
var
  LBase: PByte;
  LTotal, LPos, LStart, LEnd_: NativeUInt;
  LFound: Boolean;
  nbuff: TMS64;
  Len: Integer;
begin
  Result := 0;
  LTotal := FSwapBuff.Size;
  if LTotal < 4 then
      exit;

  LBase := PByte(FSwapBuff.PositionAsPtr(0));
  LPos := 0;
  while LPos + 1 < LTotal do
    begin
      { Locate SOI (FF D8). Anything before it is framing noise. }
      LFound := False;
      LStart := LPos;
      while LStart + 1 < LTotal do
        begin
          if (LBase[LStart] = $FF) and (LBase[LStart + 1] = $D8) then
            begin
              LFound := True;
              break;
            end;
          inc(LStart);
        end;
      if not LFound then
          break;

      { Locate the matching EOI (FF D9). In entropy coded data an FF byte is
        always followed by a stuffed 00, so FFD9 cannot occur inside a scan. }
      LFound := False;
      LEnd_ := LStart + 2;
      while LEnd_ + 1 < LTotal do
        begin
          if (LBase[LEnd_] = $FF) and (LBase[LEnd_ + 1] = $D9) then
            begin
              LFound := True;
              break;
            end;
          inc(LEnd_);
        end;
      if not LFound then
        begin
          { Still arriving: keep it from the SOI so the next call completes it. }
          LPos := LStart;
          break;
        end;

      Len := Integer(LEnd_ + 2 - LStart);
      if av_new_packet(FAVPacket_ptr, Len) < 0 then
        begin
          DoStatus('could not allocate a %d byte MJPEG packet', [Len]);
          break;
        end;
      CopyPtr(LBase + LStart, FAVPacket_ptr^.data, Len);
      inc(Result, DecodeParsedPacket);
      av_packet_unref(FAVPacket_ptr);

      LPos := LEnd_ + 2;
    end;

  { Drop what was consumed, keep the tail of a picture that is still arriving. }
  if LPos >= FSwapBuff.Size then
      FSwapBuff.Clear
  else
    begin
      nbuff := TMS64.CustomCreate(FSwapBuff.Delta);
      FSwapBuff.Position := LPos;
      nbuff.CopyFrom(FSwapBuff, FSwapBuff.Size - LPos);
      FSwapBuff.NewParam(nbuff);
      nbuff.DiscardMemory;
      disposeObject(nbuff);
    end;
end;

function TFFMPEG_VideoStreamReader.WriteBuffer(p: Pointer; siz: NativeUInt): integer;
var
  np: Pointer;
  nsiz: NativeUInt;
  bufPos: int64;
  r: integer;
  nbuff: TMS64;
begin
  Result := 0;
  if (p = nil) or (siz = 0) then
      exit;
  if (FAVParser = nil) or (FVideoCodecCtx = nil) or (FAVPacket_ptr = nil) then
      exit;

  Critical.Lock;
  try
      np := p;
      nsiz := siz;
      DoWrite_Buffer_Before(np, nsiz);

      FSwapBuff.Position := FSwapBuff.Size;
      FSwapBuff.WritePtr(np, nsiz);

      if FMJPEG_Stream then
          Result := WriteBuffer_MJPEG
      else
        begin
          bufPos := 0;
          while FSwapBuff.Size - bufPos > 0 do
            begin
              r := av_parser_parse2(FAVParser, FVideoCodecCtx, @FAVPacket_ptr^.data, @FAVPacket_ptr^.Size,
                FSwapBuff.PositionAsPtr(bufPos), FSwapBuff.Size - bufPos, AV_NOPTS_VALUE, AV_NOPTS_VALUE, 0);

              if r < 0 then
                begin
                  DoStatus('parser error: %s', [av_err2str(r)]);
                  break;
                end;

              inc(bufPos, r);

              if FAVPacket_ptr^.Size <> 0 then
                begin
                  inc(Result, DecodeParsedPacket);
                  { The parser owns the buffer this packet points at, so the packet
                    must be emptied before the next parse call reuses the slot. }
                  av_packet_unref(FAVPacket_ptr);
                end;
            end;

          if FSwapBuff.Size - bufPos > 0 then
            begin
              { Keep the bytes the parser could not consume yet. }
              nbuff := TMS64.CustomCreate(FSwapBuff.Delta);
              FSwapBuff.Position := bufPos;
              nbuff.CopyFrom(FSwapBuff, FSwapBuff.Size - bufPos);
              FSwapBuff.NewParam(nbuff);
              nbuff.DiscardMemory;
              disposeObject(nbuff);
            end
          else
              FSwapBuff.Clear;
        end;
  finally
      Critical.UnLock;
  end;

  DoWrite_Buffer_After(np, nsiz, Result);
end;

function TFFMPEG_VideoStreamReader.Drain: integer;
var
  r: Integer;
begin
  Result := 0;
  Critical.Lock;
  try
      if (FVideoCodecCtx = nil) or (FFrame = nil) then
          exit;

      { The parser holds the last frame until it sees a following start code.
        Feeding it a zero-length buffer forces that frame out; without this the
        final frame of every stream was silently dropped. }
      if (FAVParser <> nil) and (FAVPacket_ptr <> nil) then
        begin
          r := av_parser_parse2(FAVParser, FVideoCodecCtx,
            @FAVPacket_ptr^.data, @FAVPacket_ptr^.Size, nil, 0,
            AV_NOPTS_VALUE, AV_NOPTS_VALUE, 0);
          if (r >= 0) and (FAVPacket_ptr^.Size > 0) then
            begin
              inc(Result, DecodeParsedPacket);
              av_packet_unref(FAVPacket_ptr);
            end
          else if r < 0 then
              DoStatus('drain: parser flush failed: %s', [av_err2str(r)]);
        end;

      { Ask the decoder to emit everything it still holds. A nil packet is the
        documented end-of-stream marker of the send/receive API. }
      r := avcodec_send_packet(FVideoCodecCtx, nil);
      if r < 0 then
        begin
          DoStatus('drain: send_packet(nil) failed: %s', [av_err2str(r)]);
          exit;
        end;
      while True do
        begin
          r := avcodec_receive_frame(FVideoCodecCtx, FFrame);
          if r = AVERROR_EAGAIN then
              break;
          if r < 0 then
            begin
              { AVERROR_EOF is the normal end of the drain. }
              if r <> AVERROR_EOF then
                  DoStatus('drain: receive_frame failed: %s', [av_err2str(r)]);
              break;
            end;
          if DecodeFrameToPool then
              inc(Result);
        end;

      { Leave the decoder usable for a following stream segment. }
      avcodec_flush_buffers(FVideoCodecCtx);
      FEof := True;
      FSwapBuff.Clear;
  finally
      Critical.UnLock;
  end;
end;

function TFFMPEG_VideoStreamReader.WriteBuffer(stream_: TCore_Stream): integer;
const
  C_Chunk_Buff_Size = 1 * 1024 * 1024;
var
  tempBuff: Pointer;
  chunk: NativeInt;
begin
  if stream_ is TMS64 then
    begin
      Result := WriteBuffer(TMS64(stream_).Memory, stream_.Size);
      exit;
    end;
  if stream_ is TMemoryStream then
    begin
      Result := WriteBuffer(TMemoryStream(stream_).Memory, stream_.Size);
      exit;
    end;

  Result := 0;
  tempBuff := System.GetMemory(C_Chunk_Buff_Size);
  try
      stream_.Position := 0;
      while (stream_.Position < stream_.Size) do
        begin
          chunk := umlMin(stream_.Size - stream_.Position, C_Chunk_Buff_Size);
          if chunk <= 0 then
              break;
          stream_.Read(tempBuff^, chunk);
          inc(Result, WriteBuffer(tempBuff, chunk));
        end;
  finally
      System.FreeMemory(tempBuff);
  end;
end;

function TFFMPEG_VideoStreamReader.DecodedRasterNum: integer;
begin
  Critical.Lock;
  Result := FVideoRasterPool.Count;
  Critical.UnLock;
end;

function TFFMPEG_VideoStreamReader.LockVideoPool: TMR_List;
begin
  Critical.Lock;
  Result := FVideoRasterPool;
end;

procedure TFFMPEG_VideoStreamReader.UnLockVideoPool(freeRaster_: Boolean);
var
  i: integer;
begin
  if freeRaster_ then
    begin
      for i := 0 to FVideoRasterPool.Count - 1 do
          disposeObject(FVideoRasterPool[i]);
      FVideoRasterPool.Clear;
    end;
  Critical.UnLock;
end;

procedure TFFMPEG_VideoStreamReader.UnLockVideoPool();
begin
  UnLockVideoPool(False);
end;

procedure TFFMPEG_VideoStreamReader.ClearVideoPool;
begin
  LockVideoPool();
  UnLockVideoPool(True);
end;

initialization

// Buffer size used for online video(rtsp or rtmp), 720p 1080p 2K 4K 8K support
{$IFDEF CPU64}
FFMPEG_Reader_BufferSize := 8 * 1024 * 1024;
{$ELSE CPU64}
FFMPEG_Reader_BufferSize := 2 * 1024 * 1024;
{$ENDIF CPU64}

end.





