{ ****************************************************************************** }
{ * FFmpeg per stream extraction tool V2.0 (FFmpeg 9.0.2)                      * }
{ ****************************************************************************** }
(*
 * This unit pulls decoded frames out of a container, one frame per call, and
 * lets the caller convert them to BGRA with an optional fitted size. It is the
 * old V2.0 API of the 4.0.2 library, re-derived against FFmpeg 9.0.2.
 *
 * The public surface is unchanged, so Z.AI, VideoDB2.0 and the demo projects
 * keep working. Everything below the surface had to change with the new
 * library; each change is listed here, and repeated at the site, because a
 * silent change would be worse than a documented one.
 *
 *   1. AVStream has no codec context any more (removed in 8.0). Every stream
 *      now owns its AVCodecContext: avcodec_alloc_context3 +
 *      avcodec_parameters_to_context + avcodec_free_context. The old code
 *      borrowed a context it did not own and then closed it - with 9.0.2 that
 *      is a use after free of the stream's parameters.
 *   2. avcodec_close / av_free_packet / avpicture_* are gone:
 *      avcodec_free_context, av_packet_free, av_image_alloc or a plain
 *      av_malloc buffer replace them.
 *   3. The old ReadAndDecodeFrame called itself on AVERROR(EAGAIN). On a
 *      multi frame packet this recursed once per frame and could overflow the
 *      stack; on a stalled stream it could recurse forever. It is now a
 *      single loop with an explicit poll step.
 *   4. EOF used to flush and `continue`, which spun the loop at the end of
 *      every file. End of stream is now a remembered state; the decoders are
 *      drained once (a nil packet each) and the frames still inside them are
 *      delivered before dsError is returned.
 *   5. Seek used AVSEEK_FLAG_ANY, which lands on any frame - including one
 *      whose references are missing, so the decoder produced garbage. It now
 *      seeks backward to a keyframe and discards the pre-roll frames, so the
 *      next read returns the first frame at or after the target time.
 *   6. Frame time came from the demuxed packet, which for B frame streams is
 *      neither the frame's presentation time nor monotonic. It now comes from
 *      AVFrame.best_effort_timestamp, scaled with the stream time base and
 *      normalised against the stream start time.
 *   7. Output geometry was class wide (Width/Height), so the last video
 *      stream of a multi video file decided the size of all of them. It is
 *      now per stream (Out_Width/Out_Height), and the transform keeps one
 *      scaler and one output buffer per stream.
 *   8. The scaler wrote into avpicture_fill memory without knowing its
 *      stride. The output BGRA buffer here is allocated as W*4 bytes per line,
 *      exactly the raster layout, so `borrow` (SetWorkMemory) is valid for
 *      every width and not only for widths that happen to be 32 byte aligned.
 *   9. OpenURL did not close the previous input, and Close kept Ready true,
 *      so a second OpenURL leaked the first file and info functions kept
 *      reporting a stream that no longer existed.
 *  10. Audio frame rate was reported from r_frame_rate, which is 0/0 for
 *      audio. Audio PSF is the sample rate now.
 *  11. Counters and packet numbers only advance for packets that really
 *      reached a decoder, so a disabled stream no longer looks busy.
 *
 * Anything below that looks like the old code is the old code on purpose.
 *)

unit Z.FFMPEG.ExtractTool;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses Math,
{$IFDEF FPC}
  Z.FPC.GenericList,
{$ENDIF FPC}
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.UnicodeMixedLib,
  Z.MemoryStream, Z.MemoryRaster,
  Z.Geometry2D,
  Z.Status,
  Z.FFMPEG, Z.FFMPEG.GPU;

type
  TFFMPEG_Extract_Tool = class;

  { Per stream state: its own decoder, its own input frame, its own BGRA
    scaler and output buffer, and its own output geometry. }
  TFFMPEG_Extract_Tool_Codec_Stream_ = record
    CodecContext: PAVCodecContext;
    Codec: PAVCodec;
    StreamIndex: integer;
    Stream: PAVStream;
    SWS_CTX: PSwsContext;
    FrameRGB: PAVFrame;
    FrameRGB_buffer: PByte;
    SWR_CTX: PSwrContext;         // kept for API compatibility, unused here
    Frame: PAVFrame;
    TB: Double;                   // stream time base in seconds per tick
    // additive state
    Out_Width, Out_Height: integer; // BGRA target geometry of this stream
    Last_Time: Double;              // last known presentation time, seconds
    Sent_EOF, Drained: Boolean;     // end of stream bookkeeping
    { Hardware decoding for this stream: the device the context was opened on,
      the device pixel format the decoder was told to produce, the system
      memory mirror the frames are downloaded into, and the format the scaler
      was last built for (a hardware decoder can fall back at the first
      frame, which changes it). }
    GPU_Active: Boolean;
    GPU_Pix_Fmt: TAVPixelFormat;
    GPU_Device_Type: integer;
    GPU_Backend: string;
    GPU_SW_Frame: PAVFrame;
    GPU_Device_Ref: PAVBufferRef;
    SWS_Src_Fmt: TAVPixelFormat;
    procedure Init;
    procedure Free;
    function IsVideo: Boolean;
    function IsAudio: Boolean;
  end;

  PFFMPEG_Extract_Tool_Codec_Stream_ = ^TFFMPEG_Extract_Tool_Codec_Stream_;
  TFFMPEG_Extract_Tool_Codec_Stream_Pool_Decl = TGenericsList<PFFMPEG_Extract_Tool_Codec_Stream_>;

  TFFMPEG_Extract_Tool_Codec_Stream_Pool = class(TFFMPEG_Extract_Tool_Codec_Stream_Pool_Decl)
  public
    { Same single switch as the rest of the binding: when True the pool tries
      the hardware decoders of this platform first and uses the software
      decoder when none of them really opens. }
    GPU: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure Clean;
    { One video stream on hardware, when this machine really has it. False
      means nothing was touched and the caller must build a software decoder. }
    function Try_Open_GPU(p: PFFMPEG_Extract_Tool_Codec_Stream_;
      par: PAVCodecParameters): Boolean;
    procedure BuildCodec(FFormatCtx: PAVFormatContext);
  end;

  TFFMPEG_Extract_Tool_Video_Transform = class(TCore_Object_Intermediate)
  public
    Trigger: TFFMPEG_Extract_Tool;
    Width, Height: integer;      // geometry of the first video stream
    Ready: Boolean;
    constructor Create(Trigger_: TFFMPEG_Extract_Tool; Width_, Height_: TGeoFloat);
    destructor Destroy; override;
    procedure Transform(Input: PFFMPEG_Extract_Tool_Codec_Stream_; Output_: TRaster; CopyFrame_: Boolean);
  end;

  TDecode_State = (dsVideo, dsAudio, dsIgnore, dsError);
  TOn_Frame = procedure(Sender: TFFMPEG_Extract_Tool; Codec_Stream_: PFFMPEG_Extract_Tool_Codec_Stream_) of object;
  TVideoStream_Size_Pool = TBigList<TRectV2>;

  TFFMPEG_Extract_Tool = class(TCore_Object_Intermediate)
  private
    FURL: TPascalString;
    FFormatCtx: PAVFormatContext;
    FPacket: PAVPacket;
    FCodec_Stream_Pool: TFFMPEG_Extract_Tool_Codec_Stream_Pool;
    FEof: Boolean;            // the demuxer reported end of stream
    FDrained: Boolean;        // the decoders were already fed the end marker
    FPending: Boolean;        // Seek pre-rolled a frame that must be returned
    FLast_State: TDecode_State;
    FGPU_Requested: Boolean;
    FGPU_Active: Boolean;
    FGPU_Backend: string;
    function Is_Enabled(CS: PFFMPEG_Extract_Tool_Codec_Stream_): Boolean;
    function Publish(CS: PFFMPEG_Extract_Tool_Codec_Stream_; Fire_Events: Boolean): TDecode_State;
    function Poll_Frames(Fire_Events: Boolean): TDecode_State;
    procedure Send_End_Marker;
    procedure Flush_Decoders;
    function Read_Core(Fire_Events: Boolean): TDecode_State;
    function Find_Stream(const Index: integer): PFFMPEG_Extract_Tool_Codec_Stream_;
  public
    Current_Video, Current_Audio: PFFMPEG_Extract_Tool_Codec_Stream_;
    // state
    Current_VideoStream_Time: Double;
    Current_AudioStream_Time: Double;
    Current_Video_Frame: Int64;
    Current_Audio_Frame: Int64;
    Current_Video_Packet_Num: Int64;
    Current_Audio_Packet_Num: Int64;
    Width, Height: integer;
    Ready: Boolean;
    Enabled_Video: Boolean; // video default is enabled
    Enabled_Audio: Boolean; // audio default is disable
    OnVideo, OnAudio: TOn_Frame;
    property URL: TPascalString read FURL;
    { The single GPU switch, same meaning as in the Writer and the Reader: try
      the hardware decoders this machine can run, fall back to software when
      none works. Set it before OpenURL(). Read the result from GPU_Active /
      GPU_Backend afterwards. }
    property GPU: Boolean read FGPU_Requested write FGPU_Requested;
    property GPU_Active: Boolean read FGPU_Active;
    property GPU_Backend: string read FGPU_Backend;

    constructor Create(const URL_: TPascalString); overload;
    constructor Create(const URL_: TPascalString; const RTSP_Used_TCP_: Boolean); overload;
    destructor Destroy; override;
    function OpenURL(const URL_: TPascalString): Boolean; overload;
    function OpenURL(const URL_: TPascalString; const RTSP_Used_TCP_: Boolean): Boolean; overload;
    function ReadAndDecodeFrame(): TDecode_State;
    procedure Close;
    procedure Seek(second: Double);
    function Get_VideoStream_Fit(Width_, Height_: TGeoFloat): TVideoStream_Size_Pool;

    // video info
    function VideoTotal: Double;
    function CurrentVideoStream_Total_Frame: Int64;
    function CurrentVideoStream_PerSecond_Frame(): Double;
    function CurrentVideoStream_PerSecond_FrameRound(): integer;
    property VideoPSF: Double read CurrentVideoStream_PerSecond_Frame;

    // Audio info
    function AudioTotal: Double;
    function CurrentAudioStream_Total_Frame: Int64;
    function CurrentAudioStream_PerSecond_Frame(): Double;
    function CurrentAudioStream_PerSecond_FrameRound(): integer;
    property AudioPSF: Double read CurrentAudioStream_PerSecond_Frame;
  end;

implementation

const
  { A seek pre-roll stops at the first frame whose presentation time is at
    least the target minus this tolerance, so a 25 fps stream cannot overshoot
    by a whole frame. }
  C_Seek_Tolerance = 0.0005;
  { Hard stop for the pre-roll, so a damaged file cannot hang the caller. }
  C_Max_Preroll_Frames = 900;

{ Presentation time of one decoded frame in seconds relative to the stream
  start, or -1 when the stream carries no timing at all (raw elementary
  streams often do). }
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
  if st^.start_time <> AV_NOPTS_VALUE then
      Result := Result - st^.start_time * av_q2d(st^.time_base);
end;

{ Allocates an AVFrame whose only plane is a contiguous BGRA buffer of
  W*4 bytes per line. A plain av_malloc buffer is used instead of av_image_alloc
  on purpose: av_image_alloc aligns the stride, and a raster borrowed with
  SetWorkMemory must be exactly W*H*4 bytes to stay valid. The frame does not
  own the buffer (no AVBufferRef is attached), so the caller frees both. }
function Alloc_BGRA_Frame(const W, H: Integer; var Frame: PAVFrame; var Buffer: PByte): Boolean;
var
  Bytes: Int64;
begin
  Result := False;
  Frame := nil;
  Buffer := nil;
  if (W <= 0) or (H <= 0) then
      exit;
  Bytes := Int64(W) * Int64(H) * 4;
  Frame := av_frame_alloc();
  if Frame = nil then
      exit;
  Buffer := PByte(av_malloc(NativeUInt(Bytes)));
  if Buffer = nil then
    begin
      av_frame_free(@Frame);
      exit;
    end;
  Frame^.format := Ord(AV_PIX_FMT_BGRA);
  Frame^.width := W;
  Frame^.height := H;
  Frame^.data[0] := Buffer;
  Frame^.linesize[0] := W * 4;
  Result := True;
end;

{ ---------------------------- stream record ------------------------------ }

procedure TFFMPEG_Extract_Tool_Codec_Stream_.Init;
begin
  CodecContext := nil;
  Codec := nil;
  StreamIndex := -1;
  Stream := nil;
  FrameRGB := nil;
  FrameRGB_buffer := nil;
  SWS_CTX := nil;
  SWR_CTX := nil;
  Frame := nil;
  TB := 0;
  Out_Width := 0;
  Out_Height := 0;
  Last_Time := 0;
  Sent_EOF := False;
  Drained := False;
  { The hardware fields must start at their "nothing opened" values: a record
    from new() is not zeroed for managed fields and the destructor tests the
    frame pointers. }
  GPU_Active := False;
  GPU_Pix_Fmt := AV_PIX_FMT_NONE;
  GPU_Device_Type := GPU_No_Device;
  GPU_Backend := 'software';
  GPU_SW_Frame := nil;
  GPU_Device_Ref := nil;
  SWS_Src_Fmt := AV_PIX_FMT_NONE;
end;

procedure TFFMPEG_Extract_Tool_Codec_Stream_.Free;
begin
  // Order matters: the context owns buffers that reference the frame allocator,
  // so it goes first; the BGRA buffer is ours and is released explicitly.
  if CodecContext <> nil then
      avcodec_free_context(@CodecContext);
  if SWS_CTX <> nil then
      sws_freeContext(SWS_CTX);
  if FrameRGB_buffer <> nil then
      av_freep(@FrameRGB_buffer);
  if FrameRGB <> nil then
      av_frame_free(@FrameRGB);
  if SWR_CTX <> nil then
      swr_free(@SWR_CTX);
  if Frame <> nil then
      av_frame_free(@Frame);
  if GPU_SW_Frame <> nil then
      av_frame_free(@GPU_SW_Frame);
  if GPU_Device_Ref <> nil then
      av_buffer_unref(@GPU_Device_Ref);

  CodecContext := nil;
  Codec := nil;
  StreamIndex := -1;
  Stream := nil;
  FrameRGB := nil;
  FrameRGB_buffer := nil;
  SWS_CTX := nil;
  SWR_CTX := nil;
  Frame := nil;
  Out_Width := 0;
  Out_Height := 0;
  Last_Time := 0;
  Sent_EOF := False;
  Drained := False;
  GPU_Active := False;
  GPU_Pix_Fmt := AV_PIX_FMT_NONE;
  GPU_Device_Type := GPU_No_Device;
  GPU_SW_Frame := nil;
  GPU_Device_Ref := nil;
  SWS_Src_Fmt := AV_PIX_FMT_NONE;
end;

function TFFMPEG_Extract_Tool_Codec_Stream_.IsVideo: Boolean;
begin
  Result := (CodecContext <> nil) and (CodecContext^.codec_type = AVMEDIA_TYPE_VIDEO);
end;

function TFFMPEG_Extract_Tool_Codec_Stream_.IsAudio: Boolean;
begin
  Result := (CodecContext <> nil) and (CodecContext^.codec_type = AVMEDIA_TYPE_AUDIO);
end;

{ ------------------------------- pool ------------------------------------ }

constructor TFFMPEG_Extract_Tool_Codec_Stream_Pool.Create;
begin
  inherited Create;
end;

destructor TFFMPEG_Extract_Tool_Codec_Stream_Pool.Destroy;
begin
  Clean;
  inherited Destroy;
end;

procedure TFFMPEG_Extract_Tool_Codec_Stream_Pool.Clean;
var
  i: integer;
begin
  for i := 0 to Count - 1 do
      Items[i]^.Free;
  inherited Clear;
end;

{ Walks the decoder plans of this codec and returns True only when a context
  really opened: a hardware device on the normal decoder, or a self contained
  named decoder (V4L2-M2M / MMAL / RKMPP) where the kernel provides one. On
  False the record is untouched, so the caller carries on with the software
  decoder. That is the whole tolerance story for the players: worst case they
  behave exactly like before the switch existed. }
function TFFMPEG_Extract_Tool_Codec_Stream_Pool.Try_Open_GPU(
  p: PFFMPEG_Extract_Tool_Codec_Stream_; par: PAVCodecParameters): Boolean;
var
  h: TFFMPEG_GPU_Decoder_Handle;
begin
  Result := FFMPEG_GPU_Open_Decoder_Any(p^.Codec, par, h);
  if not Result then
      exit;
  p^.Codec := h.Codec;
  p^.CodecContext := h.Context;
  p^.GPU_Device_Ref := h.Device_Ref;
  p^.GPU_Device_Type := h.Device_Type;
  p^.GPU_Pix_Fmt := h.Pix_Fmt;
  p^.GPU_Backend := h.Backend;
  p^.GPU_Active := True;
  DoStatus('extract: stream %d decoding through %s', [p^.StreamIndex, h.Backend]);
end;

procedure TFFMPEG_Extract_Tool_Codec_Stream_Pool.BuildCodec(FFormatCtx: PAVFormatContext);
var
  i, r: integer;
  av_st: PAVStream;
  par: PAVCodecParameters;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
begin
  if FFormatCtx = nil then
      exit;
  for i := 0 to FFormatCtx^.nb_streams - 1 do
    begin
      av_st := av_stream_get(FFormatCtx, i);
      if av_st = nil then
          continue;
      par := av_st^.codecpar;
      if par = nil then
          continue;
      if not(par^.codec_type in [AVMEDIA_TYPE_VIDEO, AVMEDIA_TYPE_AUDIO]) then
          continue;

      new(p);
      p^.Init;
      p^.StreamIndex := i;
      p^.Stream := av_st;
      p^.TB := av_q2d(av_st^.time_base);

      { Hardware first when the switch is on, but only for video: an audio
        stream has nothing to decode on a video device. Try_Open_GPU leaves
        the record untouched when nothing opened, so the code below is the
        software path in every other case. }
      if GPU and (par^.codec_type = AVMEDIA_TYPE_VIDEO) and Try_Open_GPU(p, par) then
        begin
          { Without pkt_timebase the decoder cannot convert packet timestamps
            into frame timestamps and best_effort_timestamp stays
            AV_NOPTS_VALUE. }
          p^.CodecContext^.pkt_timebase := av_st^.time_base;
        end
      else
        begin
          p^.Codec := avcodec_find_decoder(par^.codec_id);
          if p^.Codec = nil then
            begin
              DoStatus('extract: unsupported codec id %d on stream %d', [integer(par^.codec_id), i]);
              dispose(p);
              continue;
            end;

          p^.CodecContext := avcodec_alloc_context3(p^.Codec);
          if p^.CodecContext = nil then
            begin
              DoStatus('extract: avcodec_alloc_context3 failed on stream %d', [i]);
              dispose(p);
              continue;
            end;

          r := avcodec_parameters_to_context(p^.CodecContext, par);
          if r < 0 then
            begin
              DoStatus('extract: parameters_to_context failed on stream %d: %s', [i, av_err2str(r)]);
              p^.Free;
              dispose(p);
              continue;
            end;

          { Without pkt_timebase the decoder cannot convert packet timestamps
            into frame timestamps and best_effort_timestamp stays
            AV_NOPTS_VALUE. }
          p^.CodecContext^.pkt_timebase := av_st^.time_base;

          r := avcodec_open2(p^.CodecContext, p^.Codec, nil);
          if r < 0 then
            begin
              DoStatus('extract: could not open %s on stream %d: %s',
                [string(AnsiString(p^.Codec^.name)), i, av_err2str(r)]);
              p^.Free;
              dispose(p);
              continue;
            end;
        end;

      p^.Frame := av_frame_alloc();
      if p^.Frame = nil then
        begin
          DoStatus('extract: av_frame_alloc failed on stream %d', [i]);
          p^.Free;
          dispose(p);
          continue;
        end;

      Add(p);
    end;
end;

{ ---------------------------- video transform ---------------------------- }

constructor TFFMPEG_Extract_Tool_Video_Transform.Create(Trigger_: TFFMPEG_Extract_Tool; Width_, Height_: TGeoFloat);
var
  i: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
  src_w, src_h, want_w, want_h: integer;
  R: TRectV2;
begin
  inherited Create;
  Trigger := Trigger_;
  Ready := False;
  Width := 0;
  Height := 0;

  if not Trigger.Enabled_Video then
      exit;

  for i := 0 to Trigger.FCodec_Stream_Pool.Count - 1 do
    begin
      p := Trigger.FCodec_Stream_Pool[i];
      if not p^.IsVideo then
          continue;
      src_w := p^.CodecContext^.width;
      src_h := p^.CodecContext^.height;
      if (src_w <= 0) or (src_h <= 0) then
          continue;

      if Width_ <= 0 then
          want_w := src_w
      else
          want_w := Round(Width_);
      if Height_ <= 0 then
          want_h := src_h
      else
          want_h := Round(Height_);

      R := FitRect(src_w, src_h, RectV2(0, 0, want_w, want_h));
      p^.Out_Width := Round(RectWidth(R));
      p^.Out_Height := Round(RectHeight(R));
      if (p^.Out_Width <= 0) or (p^.Out_Height <= 0) then
          continue;

      if not Alloc_BGRA_Frame(p^.Out_Width, p^.Out_Height, p^.FrameRGB, p^.FrameRGB_buffer) then
        begin
          DoStatus('extract: could not allocate the BGRA frame of stream %d', [p^.StreamIndex]);
          continue;
        end;

      p^.SWS_CTX := sws_getContext(src_w, src_h, p^.CodecContext^.pix_fmt,
        p^.Out_Width, p^.Out_Height, AV_PIX_FMT_BGRA,
        Integer(SWS_BILINEAR), nil, nil, nil);
      p^.SWS_Src_Fmt := p^.CodecContext^.pix_fmt;
      if p^.SWS_CTX = nil then
        begin
          DoStatus('extract: sws_getContext failed on stream %d', [p^.StreamIndex]);
          av_freep(@p^.FrameRGB_buffer);
          av_frame_free(@p^.FrameRGB);
          continue;
        end;

      if not Ready then
        begin
          // The tool reports the geometry of the first usable video stream,
          // which is the one a single picture consumer will show.
          Width := p^.Out_Width;
          Height := p^.Out_Height;
        end;
      Ready := True;
    end;
end;

destructor TFFMPEG_Extract_Tool_Video_Transform.Destroy;
var
  i: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
begin
  { The scaler and the buffer belong to the stream record, and the pool is
    owned by the tool, so destroying the transform must release exactly the
    per stream resources it allocated and nothing else. }
  if Trigger <> nil then
    for i := 0 to Trigger.FCodec_Stream_Pool.Count - 1 do
      begin
        p := Trigger.FCodec_Stream_Pool[i];
        if p^.SWS_CTX <> nil then
          begin
            sws_freeContext(p^.SWS_CTX);
            p^.SWS_CTX := nil;
          end;
        if p^.FrameRGB_buffer <> nil then
          begin
            av_freep(@p^.FrameRGB_buffer);
            p^.FrameRGB := nil;
          end;
        if p^.FrameRGB <> nil then
          begin
            av_frame_free(@p^.FrameRGB);
            p^.FrameRGB := nil;
          end;
        p^.Out_Width := 0;
        p^.Out_Height := 0;
      end;
  inherited Destroy;
end;

procedure TFFMPEG_Extract_Tool_Video_Transform.Transform(Input: PFFMPEG_Extract_Tool_Codec_Stream_; Output_: TRaster; CopyFrame_: Boolean);
var
  src: PAVFrame;
  fmt: TAVPixelFormat;
begin
  if (not Ready) or (Input = nil) or (Input^.Frame = nil) then
      exit;

  { A hardware decoded frame lives in device memory and cannot be handed to
    sws_scale(); take the system memory mirror instead. Source_Frame nils out
    the format when the transfer fails, which means there is no picture to
    convert at all. }
  src := Input^.Frame;
  if Input^.GPU_Active then
    begin
      src := FFMPEG_GPU_Source_Frame(Input^.Frame, Input^.GPU_SW_Frame, Input^.GPU_Pix_Fmt);
      if src = nil then
        begin
          { A device that accepted a context and then refused the frames is
            the common case on machines without a usable GPU. Report the
            stream as software and let the decoder carry on: it decodes into
            system memory in exactly that situation. }
          if Input^.GPU_Pix_Fmt <> AV_PIX_FMT_NONE then
            begin
              Input^.GPU_Active := False;
              Input^.GPU_Pix_Fmt := AV_PIX_FMT_NONE;
              Input^.GPU_Backend := 'software';
              DoStatus('extract: stream %d lost its hardware frames, continuing in software',
                [Input^.StreamIndex]);
              src := Input^.Frame;
            end;
        end;
    end;
  if src = nil then
      exit;

  { A frame whose size differs from the one the scaler was built for cannot be
    converted; guessing would corrupt the picture, so it is reported instead. }
  if (src^.width <> Input^.CodecContext^.width) or
    (src^.height <> Input^.CodecContext^.height) then
    begin
      DoStatus('extract: frame %dx%d differs from the scaler %dx%d',
        [src^.width, src^.height,
        Input^.CodecContext^.width, Input^.CodecContext^.height]);
      exit;
    end;

  { The first frame decides the real format: a hardware decoder that did not
    engage delivers the software format on the same context. Rebuild the
    scaler when the delivered format is not the one it was built for. }
  fmt := TAVPixelFormat(src^.format);
  if fmt <> Input^.SWS_Src_Fmt then
    begin
      if Input^.SWS_CTX <> nil then
          sws_freeContext(Input^.SWS_CTX);
      Input^.SWS_CTX := sws_getContext(src^.width, src^.height, fmt,
        Input^.Out_Width, Input^.Out_Height, AV_PIX_FMT_BGRA,
        Integer(SWS_BILINEAR), nil, nil, nil);
      Input^.SWS_Src_Fmt := fmt;
      if Input^.SWS_CTX = nil then
        begin
          DoStatus('extract: sws_getContext failed for format %d on stream %d',
            [integer(fmt), Input^.StreamIndex]);
          exit;
        end;
    end;

  if (Input^.FrameRGB = nil) then
      exit;

  if sws_scale(Input^.SWS_CTX, av_frame_data_ptr(src), av_frame_line_ptr(src),
    0, src^.height,
    av_frame_data_ptr(Input^.FrameRGB), av_frame_line_ptr(Input^.FrameRGB)) <> Input^.Out_Height then
    begin
      DoStatus('extract: sws_scale produced a short frame');
      exit;
    end;

  if CopyFrame_ then
    begin
      Output_.SetSize(Input^.Out_Width, Input^.Out_Height);
      // The buffer is W*4 aligned by construction, so one straight copy is
      // both exact and fast.
      CopyPtr(Input^.FrameRGB^.data[0], Output_.DirectBits, Input^.Out_Width * Input^.Out_Height * 4);
    end
  else
      Output_.SetWorkMemory(Input^.FrameRGB^.data[0], Input^.Out_Width, Input^.Out_Height);
end;

{ ------------------------------- the tool -------------------------------- }

constructor TFFMPEG_Extract_Tool.Create(const URL_: TPascalString);
begin
  inherited Create;
  OnVideo := nil;
  OnAudio := nil;
  Enabled_Video := True;
  Enabled_Audio := False;
  Ready := False;
  Width := 0;
  Height := 0;
  Current_Video := nil;
  Current_Audio := nil;
  FFormatCtx := nil;
  FPacket := nil;
  FEof := False;
  FDrained := False;
  FPending := False;
  FLast_State := dsError;
  FGPU_Requested := FFMPEG_GPU_Default;
  FGPU_Active := False;
  FGPU_Backend := 'software';
  FCodec_Stream_Pool := TFFMPEG_Extract_Tool_Codec_Stream_Pool.Create;
  FCodec_Stream_Pool.GPU := FGPU_Requested;
  Ready := OpenURL(URL_);
end;

constructor TFFMPEG_Extract_Tool.Create(const URL_: TPascalString; const RTSP_Used_TCP_: Boolean);
begin
  Create(URL_);
end;

destructor TFFMPEG_Extract_Tool.Destroy;
begin
  Close;
  DisposeObject(FCodec_Stream_Pool);
  inherited Destroy;
end;

function TFFMPEG_Extract_Tool.Find_Stream(const Index: integer): PFFMPEG_Extract_Tool_Codec_Stream_;
var
  i: integer;
begin
  Result := nil;
  for i := 0 to FCodec_Stream_Pool.Count - 1 do
    if FCodec_Stream_Pool[i]^.StreamIndex = Index then
      begin
        Result := FCodec_Stream_Pool[i];
        exit;
      end;
end;

function TFFMPEG_Extract_Tool.Is_Enabled(CS: PFFMPEG_Extract_Tool_Codec_Stream_): Boolean;
begin
  Result := (CS <> nil) and ((CS^.IsVideo and Enabled_Video) or (CS^.IsAudio and Enabled_Audio));
end;

function TFFMPEG_Extract_Tool.OpenURL(const URL_: TPascalString): Boolean;
begin
  Result := OpenURL(URL_, True);
end;

function TFFMPEG_Extract_Tool.OpenURL(const URL_: TPascalString; const RTSP_Used_TCP_: Boolean): Boolean;
var
  AV_Options: PPAVDictionary;
  tmp: Pointer;
  url_buff: UTF8String;
  url_ptr: PAnsiChar;
  i, r: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
begin
  Result := False;
  // A reopen must start from a clean object; the old code reset the pointer
  // without closing the input and leaked the previous file.
  Close;
  FURL := URL_;
  Ready := False;

  AV_Options := nil;
  { FFmpeg on Windows takes a char* path as UTF-8. BuildAnsiChar emitted the
    system code page, so a path with any non ASCII character failed the
    wide-char conversion inside the file protocol with EINVAL. }
  url_buff := UTF8String(URL_.Text);
  url_ptr := PAnsiChar(url_buff);
  try
      av_dict_set(@AV_Options, 'buffer_size', '8388608', 0);
      { 9.0.2 names this option `timeout` (microseconds); `stimeout` was
        retired long ago and is now silently ignored. }
      av_dict_set(@AV_Options, 'timeout', '6000000', 0);
      av_dict_set(@AV_Options, 'max_delay', '50000000', 0);
      if RTSP_Used_TCP_ then
        begin
          av_dict_set(@AV_Options, 'rtsp_flags', 'prefer_tcp', 0);
          av_dict_set(@AV_Options, 'rtsp_transport', 'tcp', 0);
        end
      else
        begin
          av_dict_set(@AV_Options, 'rtsp_transport', 'udp', 0);
          av_dict_set(@AV_Options, 'min_port', '8000', 0);
          av_dict_set(@AV_Options, 'max_port', '20000', 0);
        end;

      r := avformat_open_input(@FFormatCtx, PAnsiChar(url_ptr), nil, @AV_Options);
      if AV_Options <> nil then
        begin
          av_dict_free(@AV_Options);
          AV_Options := nil;
        end;
      if r <> 0 then
        begin
          DoStatus('extract: could not open source %s: %s', [URL_.Text, av_err2str(r)]);
          exit;
        end;

      if avformat_find_stream_info(FFormatCtx, nil) < 0 then
        begin
          DoStatus('extract: could not find stream information %s', [URL_.Text]);
          Close;
          exit;
        end;

      if IsConsole then
          av_dump_format(FFormatCtx, 0, PAnsiChar(url_ptr), 0);

      FCodec_Stream_Pool.GPU := FGPU_Requested;
      FCodec_Stream_Pool.BuildCodec(FFormatCtx);

      { Report what the video decoders really got. A machine without usable
        hardware ends up here with every stream in software, which is the
        expected outcome, not an error. }
      FGPU_Active := False;
      FGPU_Backend := 'software';
      for i := 0 to FCodec_Stream_Pool.Count - 1 do
        begin
          p := FCodec_Stream_Pool[i];
          if p^.IsVideo and p^.GPU_Active then
            begin
              FGPU_Active := True;
              FGPU_Backend := p^.GPU_Backend;
              break;
            end;
        end;

      for i := 0 to FCodec_Stream_Pool.Count - 1 do
        begin
          p := FCodec_Stream_Pool[i];
          if (Current_Video = nil) and p^.IsVideo then
              Current_Video := p
          else if (Current_Audio = nil) and p^.IsAudio then
              Current_Audio := p;
          if (Current_Video <> nil) and (Current_Audio <> nil) then
              break;
        end;

      FPacket := av_packet_alloc();
      if FPacket = nil then
        begin
          DoStatus('extract: av_packet_alloc failed');
          Close;
          exit;
        end;

      Width := 0;
      Height := 0;
      if Current_Video <> nil then
        begin
          Width := Current_Video^.CodecContext^.width;
          Height := Current_Video^.CodecContext^.height;
        end;

      Current_VideoStream_Time := 0;
      Current_AudioStream_Time := 0;
      Current_Video_Frame := 0;
      Current_Audio_Frame := 0;
      Current_Video_Packet_Num := 0;
      Current_Audio_Packet_Num := 0;
      FEof := False;
      FDrained := False;
      FPending := False;
      FLast_State := dsError;

      Ready := FCodec_Stream_Pool.Count > 0;
      Result := Ready;
  finally
      { url_buff is a managed local, released by the compiler. }
  end;
end;

procedure TFFMPEG_Extract_Tool.Send_End_Marker;
var
  i: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
  r: integer;
begin
  { A decoder is drained by sending it one null packet; after that it returns
    every frame it still holds and then AVERROR_EOF. Sending the marker twice
    would make the second call fail, hence Sent_EOF. }
  for i := 0 to FCodec_Stream_Pool.Count - 1 do
    begin
      p := FCodec_Stream_Pool[i];
      if not Is_Enabled(p) then
          continue;
      if p^.Sent_EOF then
          continue;
      p^.Sent_EOF := True;
      r := avcodec_send_packet(p^.CodecContext, nil);
      if (r < 0) and (r <> AVERROR_EOF) then
          DoStatus('extract: could not flush stream %d: %s', [p^.StreamIndex, av_err2str(r)]);
    end;
end;

procedure TFFMPEG_Extract_Tool.Flush_Decoders;
var
  i: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
begin
  for i := 0 to FCodec_Stream_Pool.Count - 1 do
    begin
      p := FCodec_Stream_Pool[i];
      avcodec_flush_buffers(p^.CodecContext);
      p^.Sent_EOF := False;
      p^.Drained := False;
    end;
end;

function TFFMPEG_Extract_Tool.Publish(CS: PFFMPEG_Extract_Tool_Codec_Stream_; Fire_Events: Boolean): TDecode_State;
var
  t: Double;
begin
  Result := dsIgnore;
  t := FrameTimeOf(CS^.Frame, CS^.Stream);
  if t < 0 then
      t := CS^.Last_Time // raw elementary streams may carry no timing at all
  else
      CS^.Last_Time := t;

  if CS^.IsVideo then
    begin
      inc(Current_Video_Frame);
      Current_VideoStream_Time := t;
      Current_Video := CS;
      Width := CS^.Frame^.width;
      Height := CS^.Frame^.height;
      if (Width <= 0) or (Height <= 0) then
        begin
          Width := CS^.CodecContext^.width;
          Height := CS^.CodecContext^.height;
        end;
      if Fire_Events and Assigned(OnVideo) then
        try
            OnVideo(self, CS);
        except
        end;
      Result := dsVideo;
    end
  else if CS^.IsAudio then
    begin
      inc(Current_Audio_Frame);
      Current_AudioStream_Time := t;
      Current_Audio := CS;
      if Fire_Events and Assigned(OnAudio) then
        try
            OnAudio(self, CS);
        except
        end;
      Result := dsAudio;
    end;
end;

function TFFMPEG_Extract_Tool.Poll_Frames(Fire_Events: Boolean): TDecode_State;
var
  i, r: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
begin
  Result := dsIgnore;
  for i := 0 to FCodec_Stream_Pool.Count - 1 do
    begin
      p := FCodec_Stream_Pool[i];
      if not Is_Enabled(p) then
          continue;
      if p^.Drained then
          continue;
      r := avcodec_receive_frame(p^.CodecContext, p^.Frame);
      if r = 0 then
        begin
          Result := Publish(p, Fire_Events);
          exit;
        end;
      if r = AVERROR_EOF then
          p^.Drained := True
      else if r <> AVERROR_EAGAIN then
          DoStatus('extract: receive_frame on stream %d: %s', [p^.StreamIndex, av_err2str(r)]);
    end;
end;

function TFFMPEG_Extract_Tool.Read_Core(Fire_Events: Boolean): TDecode_State;
var
  r: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
  st: TDecode_State;
begin
  Result := dsError;
  if FFormatCtx = nil then
      exit;

  { One loop, no recursion: poll every enabled decoder, then read one packet.
    A packet can hold several frames, so the next call finds them in the
    decoders instead of reading ahead. }
  while True do
    begin
      st := Poll_Frames(Fire_Events);
      if st <> dsIgnore then
        begin
          FLast_State := st;
          Result := st;
          exit;
        end;

      if FEof then
        begin
          if not FDrained then
            begin
              FDrained := True;
              Send_End_Marker;
              st := Poll_Frames(Fire_Events);
              if st <> dsIgnore then
                begin
                  FLast_State := st;
                  Result := st;
                  exit;
                end;
            end;
          FLast_State := dsError;
          Result := dsError;
          exit;
        end;

      r := av_read_frame(FFormatCtx, FPacket);
      if r < 0 then
        begin
          if r <> AVERROR_EOF then
              DoStatus('extract: av_read_frame: %s', [av_err2str(r)]);
          FEof := True;
          continue;
        end;

      p := Find_Stream(FPacket^.stream_index);
      if (p = nil) or (not Is_Enabled(p)) then
        begin
          av_packet_unref(FPacket);
          continue;
        end;

      if p^.IsVideo then
          inc(Current_Video_Packet_Num)
      else
          inc(Current_Audio_Packet_Num);

      r := avcodec_send_packet(p^.CodecContext, FPacket);
      av_packet_unref(FPacket);
      if (r < 0) and (r <> AVERROR_EAGAIN) then
        begin
          { One broken packet does not justify dropping the whole file; the
            old code aborted the stream here. }
          DoStatus('extract: send_packet on stream %d: %s', [p^.StreamIndex, av_err2str(r)]);
          continue;
        end;
    end;
end;

function TFFMPEG_Extract_Tool.ReadAndDecodeFrame(): TDecode_State;
begin
  { A frame that Seek already produced must be handed out once, without
    decoding it a second time and without firing the event twice. }
  if FPending then
    begin
      FPending := False;
      Result := FLast_State;
      exit;
    end;
  Result := Read_Core(True);
end;

procedure TFFMPEG_Extract_Tool.Close;
begin
  FCodec_Stream_Pool.Clean;
  if FPacket <> nil then
      av_packet_free(@FPacket);
  if FFormatCtx <> nil then
      avformat_close_input(@FFormatCtx);

  FFormatCtx := nil;
  FPacket := nil;
  Current_Video := nil;
  Current_Audio := nil;
  Ready := False;
  Width := 0;
  Height := 0;
  Current_VideoStream_Time := 0;
  Current_AudioStream_Time := 0;
  Current_Video_Frame := 0;
  Current_Audio_Frame := 0;
  Current_Video_Packet_Num := 0;
  Current_Audio_Packet_Num := 0;
  FEof := False;
  FDrained := False;
  FPending := False;
  FLast_State := dsError;
end;

procedure TFFMPEG_Extract_Tool.Seek(second: Double);
var
  r, guard: integer;
  st: TDecode_State;
begin
  if FFormatCtx = nil then
      exit;
  if second <= 0 then
    begin
      Close;
      Ready := OpenURL(FURL);
      exit;
    end;

  { Seek backwards to the keyframe at or before the target, in the global
    time base. AVSEEK_FLAG_ANY is deliberately not used: it lands on frames
    whose references are missing, and the decoder then paints garbage. }
  r := av_seek_frame(FFormatCtx, -1, Round(second * AV_TIME_BASE), AVSEEK_FLAG_BACKWARD);
  if r < 0 then
    begin
      DoStatus('extract: seek to %.3f s failed: %s', [second, av_err2str(r)]);
      exit;
    end;

  { Anything the decoders buffered belongs to the old position. }
  Flush_Decoders;
  FEof := False;
  FDrained := False;
  FPending := False;
  FLast_State := dsError;

  { Pre-roll: decode and discard until the first frame at or after the target.
    That frame is published, and FPending makes the next read return it, so
    the caller sees a frame, not the keyframe, and no frame is decoded twice. }
  guard := 0;
  while guard < C_Max_Preroll_Frames do
    begin
      inc(guard);
      st := Read_Core(False);
      if st = dsError then
          break;
      if (st = dsVideo) and (Current_VideoStream_Time >= second - C_Seek_Tolerance) then
        begin
          FPending := True;
          break;
        end;
    end;
end;

function TFFMPEG_Extract_Tool.Get_VideoStream_Fit(Width_, Height_: TGeoFloat): TVideoStream_Size_Pool;
var
  i: integer;
  p: PFFMPEG_Extract_Tool_Codec_Stream_;
  src_w, src_h, want_w, want_h: integer;
begin
  Result := TVideoStream_Size_Pool.Create;
  for i := 0 to FCodec_Stream_Pool.Count - 1 do
    begin
      p := FCodec_Stream_Pool[i];
      if not p^.IsVideo then
          continue;
      src_w := p^.CodecContext^.width;
      src_h := p^.CodecContext^.height;
      if (src_w <= 0) or (src_h <= 0) then
          continue;
      // Each stream gets its own budget; the old code reused the first
      // stream's default for every following stream.
      if Width_ <= 0 then
          want_w := src_w
      else
          want_w := Round(Width_);
      if Height_ <= 0 then
          want_h := src_h
      else
          want_h := Round(Height_);
      Result.Add(FitRect(src_w, src_h, RectV2(0, 0, want_w, want_h)));
    end;
end;

function TFFMPEG_Extract_Tool.VideoTotal: Double;
begin
  Result := 0;
  if FFormatCtx = nil then
      exit;
  if FFormatCtx^.duration <> AV_NOPTS_VALUE then
      Result := FFormatCtx^.duration / AV_TIME_BASE;
  if Result <= 0 then
    begin
      // Raw elementary streams report no duration; the video stream may still
      // carry one.
      if (Current_Video <> nil) and (Current_Video^.Stream^.duration <> AV_NOPTS_VALUE) then
          Result := Current_Video^.Stream^.duration * Current_Video^.TB;
    end;
  if (Result < 0) or IsNan(Result) or IsInfinite(Result) then
      Result := 0;
end;

function TFFMPEG_Extract_Tool.CurrentVideoStream_Total_Frame: Int64;
var
  d: Double;
begin
  Result := 0;
  if (Current_Video = nil) or (Current_Video^.Stream = nil) then
      exit;
  if Current_Video^.Stream^.nb_frames > 0 then
      Result := Current_Video^.Stream^.nb_frames
  else
    begin
      // Most streams do not fill nb_frames; duration and frame rate do.
      d := VideoTotal;
      if d > 0 then
          Result := Round(d * CurrentVideoStream_PerSecond_Frame);
    end;
end;

function TFFMPEG_Extract_Tool.CurrentVideoStream_PerSecond_Frame(): Double;
var
  q: TAVRational;
begin
  Result := 0;
  if (Current_Video = nil) or (Current_Video^.Stream = nil) then
      exit;
  q := Current_Video^.Stream^.r_frame_rate;
  if (q.den > 0) and (q.num > 0) then
      Result := q.num / q.den
  else
    begin
      q := Current_Video^.Stream^.avg_frame_rate;
      if (q.den > 0) and (q.num > 0) then
          Result := q.num / q.den;
    end;
  if (Result < 0) or IsNan(Result) or IsInfinite(Result) then
      Result := 0;
end;

function TFFMPEG_Extract_Tool.CurrentVideoStream_PerSecond_FrameRound(): integer;
begin
  Result := Round(CurrentVideoStream_PerSecond_Frame());
end;

function TFFMPEG_Extract_Tool.AudioTotal: Double;
begin
  Result := VideoTotal;
end;

function TFFMPEG_Extract_Tool.CurrentAudioStream_Total_Frame: Int64;
var
  d: Double;
begin
  Result := 0;
  if (Current_Audio = nil) or (Current_Audio^.Stream = nil) then
      exit;
  if Current_Audio^.Stream^.nb_frames > 0 then
      Result := Current_Audio^.Stream^.nb_frames
  else
    begin
      d := AudioTotal;
      if d > 0 then
          Result := Round(d * CurrentAudioStream_PerSecond_Frame);
    end;
end;

function TFFMPEG_Extract_Tool.CurrentAudioStream_PerSecond_Frame(): Double;
begin
  { Audio has no frame rate; "frames per second" means samples per second, and
    r_frame_rate is 0/0 for audio, which is why the old code always reported
    zero. }
  Result := 0;
  if (Current_Audio = nil) or (Current_Audio^.Stream = nil) then
      exit;
  if Current_Audio^.Stream^.codecpar <> nil then
      Result := Current_Audio^.Stream^.codecpar^.sample_rate;
  if (Result <= 0) and (Current_Audio^.CodecContext <> nil) then
      Result := Current_Audio^.CodecContext^.sample_rate;
end;

function TFFMPEG_Extract_Tool.CurrentAudioStream_PerSecond_FrameRound(): integer;
begin
  Result := Round(CurrentAudioStream_PerSecond_Frame());
end;

initialization

finalization

end.

