unit Z.FFMPEG.Pusher;

{ ****************************************************************************** }
{ * Z.FFMPEG.Pusher - RTMP / RTSP / SRT / UDP live publisher                    * }
{ ****************************************************************************** }
(*
 * Publishes a Z raster stream (and optional PCM sound) to a live server, the
 * way an IP camera or an encoder box does. Two encoders and one muxer:
 *
 *   video : H.264 (libx264) or H.265 (libx265) from a TMRaster, BGRA in
 *   audio : AAC from interleaved signed 16 bit PCM (optional)
 *   muxer : chosen from the URL scheme - flv for rtmp, rtsp for rtsp,
 *           mpegts for srt / udp / rtp, the file muxer for a local path
 *
 * Why this unit exists
 * --------------------
 * TFFMPEG_Writer encodes to an elementary stream that the caller stores; it has
 * no container, no timestamps in a stream time base and no network. A live
 * publisher needs the opposite: a container, a monotonic time line, control of
 * the socket and a policy for what to do when the socket dies. Mixing both into
 * one class would have made the file writer slower and the publisher less
 * careful, so the encoder loop here is its own code.
 *
 * Industrial behaviour that is implemented, not promised
 * ------------------------------------------------------
 *  1. **Connect cannot hang.** Every blocking call (avio_open2, write) runs
 *     under an AVIOInterruptCB whose deadline is IO_Timeout_MS. A dead server
 *     that accepts the TCP connection and then says nothing is the normal
 *     failure of a field installation; without the callback the calling thread
 *     would sit inside libav forever.
 *  2. **Automatic reconnect.** A write error closes the container only - the
 *     encoders stay open - and the next Push_Raster() reopens with exponential
 *     backoff (Reconnect_Delay_MS doubling up to Reconnect_Max_Delay_MS). After
 *     a successful reopen an IDR is forced, because a server that just joined
 *     the middle of a GOP would otherwise show artefacts.
 *  3. **The time line follows the wall clock.** Video PTS is
 *     floor(elapsed * fps), not a frame counter, so a slow network or a stalled
 *     producer cannot make the stream drift away from real time; a picture that
 *     arrives after its slot is dropped instead of queueing latency.
 *  4. **Audio is resynchronised, never accumulated.** The PCM FIFO is bounded
 *     (2 s); when the audio clock and the wall clock disagree by more than half
 *     a second the FIFO is dropped and the clock re-anchored, which is what a
 *     hardware encoder does after a link outage.
 *  5. **Everything is reported.** Stats carry packets, bytes, key frames,
 *     connect attempts, write errors and the last libav error text.
 *
 * Pixel order of a TMRaster (read this before touching the scaler)
 * ----------------------------------------------------------------
 * A TRColor is laid out as the packed record TBGRAColorEntry = (B, G, R, A),
 * that is byte 0 holds blue. RColor(255, 0, 0) therefore stores $000000FF and
 * the raster must be handed to swscale as AV_PIX_FMT_BGRA. That is the default
 * here and it is what every other Z unit assumes. Code that builds its colour
 * word by hand as "r or g shl 8 or b shl 16" writes RGBA instead; such a caller
 * must set Input_Format_RGBA := True, otherwise red and blue come out swapped
 * in the published stream. Note that Z's own PNG writer and the raster
 * primitives agree with each other either way, so a saved PNG is *not* proof
 * of the memory order - only the field order of TBGRAColorEntry is.
 *
 * Not implemented (deliberately, and said out loud)
 * -------------------------------------------------
 *  * Hardware encoders. The writer unit has the GPU path; wiring NVENC / QSV /
 *    AMF device frames into a second encoder loop without a machine that has
 *    one would be untested code, so this version is software libx264 / libx265
 *    and says so through Encoder_Name.
 *  * B frames. Live publishing wants no reordering: max_b_frames is 0 and the
 *    profile is baseline/main.
 *
 * Threading: one producer thread may call Push_Raster / Push_Audio_PCM /
 * Close; every public call is serialised by Critical. Do not call Open() from
 * two threads at once and expect two sessions - there is one container.
 *
 * Licence: LGPL 2.1 or later, like the rest of the binding.
 *)

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.UnicodeMixedLib, Z.ListEngine,
  Z.MemoryStream, Z.Status, Z.MemoryRaster,
  Z.FFMPEG;

const
  FFMPEG_Pusher_Version = '1.0';

  { Defaults for a 720p surveillance grade feed. }
  C_Pusher_Width = 1280;
  C_Pusher_Height = 720;
  C_Pusher_FPS = 25;
  C_Pusher_GOP_Seconds = 2;
  C_Pusher_Video_Bitrate = 2500000;   // 2.5 Mbit/s
  C_Pusher_Audio_Bitrate = 128000;    // 128 kbit/s
  C_Pusher_Audio_Rate = 44100;
  C_Pusher_Audio_Channels = 2;

  { Ten seconds is longer than any TCP handshake over a WAN link and short
    enough that a field operator notices the difference between "slow" and
    "dead". }
  C_Pusher_IO_Timeout_MS = 10000;
  C_Pusher_Reconnect_Delay_MS = 500;
  C_Pusher_Reconnect_Max_Delay_MS = 8000;
  { Two seconds of PCM is the ceiling for a live feed: beyond that the sound
    would reach the viewer after the picture. }
  C_Pusher_Audio_Backlog_Max = 2 * 1024 * 1024;

type
  { What the publisher is doing right now.
      pus_Closed       never opened, or closed by the caller
      pus_Connecting   avio_open2 / write_header in progress
      pus_Streaming    header written, packets accepted
      pus_Reconnecting the peer went away, waiting for the backoff timer
      pus_Failed       gave up (Auto_Reconnect off, or past Reconnect_Give_Up_MS)
      pus_Waiting      opened lazily, no frame pushed yet }
  TFFMPEG_Pusher_State = (pus_Waiting, pus_Closed, pus_Connecting, pus_Streaming,
    pus_Reconnecting, pus_Failed);

  TFFMPEG_Pusher_Stats = record
    State: TFFMPEG_Pusher_State;
    Connected: Boolean;
    { wall clock seconds since the first successful connect }
    Live_Seconds: Double;
    Frames_Pushed: Int64;      // handed to Push_Raster
    Frames_Encoded: Int64;     // really encoded and handed to the muxer
    Frames_Dropped: Int64;     // skipped because their slot had passed
    Video_Packets: Int64;
    Audio_Packets: Int64;
    Audio_Samples: Int64;      // samples accepted from the caller
    Audio_Dropped: Int64;      // samples thrown away while disconnected
    Key_Frames: Int64;
    Bytes_Sent: Int64;
    Packet_Bytes: Int64;       // payload bytes of the packets actually written
    Connect_Count: Int64;      // successful avio_open2 + write_header
    Connect_Failed: Int64;     // attempts that failed
    Reconnect_Count: Int64;    // successful reopens after a break
    Write_Errors: Int64;
    Last_Error: string;
    Last_Error_Code: Integer;
    Video_Encoder: string;
    Audio_Encoder: string;
    Width, Height: Integer;
    FPS: Double;
    Video_KBps: Double;        // measured over the last second
  end;

  TFFMPEG_Pusher = class;

  { Called at the end of Open / Close and whenever the connection changes.
    Runs in the caller's thread, inside the object lock. }
  TOn_Pusher_Notify = procedure(Sender: TFFMPEG_Pusher) of object;

  TFFMPEG_Pusher = class(TCore_Object_Intermediate)
  private
    FURL: U_String;
    FMuxer_Name: string;          // 'flv' / 'rtsp' / 'mpegts' / '' (auto)
    FScheme: string;              // 'rtmp' / 'rtsp' / 'srt' / 'udp' / 'file'
    { ---- configuration, read at Open time ------------------------------ }
    FWidth, FHeight, FFPS, FVideo_GOP_Seconds: Integer;
    FVideo_Bitrate: Int64;
    FAudio_Enabled: Boolean;
    FAudio_Rate, FAudio_Channels, FAudio_Bitrate: Integer;
    FVideo_Codec_ID: TAVCodecID;
    FVideo_Encoder_Hint: string;
    FVideo_Preset: string;        // x264/x265 speed preset, 'veryfast' by default
    { False (default): the raster is BGRA, the memory order of TBGRAColorEntry.
      True: the caller built its colours as RGBA (r in byte 0). }
    FInput_Format_RGBA: Boolean;
    FIO_Timeout_MS: Integer;
    FAuto_Reconnect: Boolean;
    FReconnect_Delay_MS, FReconnect_Max_Delay_MS: Integer;
    FReconnect_Give_Up_MS: Integer;
    FPush_Timeout_Frames: Integer;
    { ---- container ------------------------------------------------------ }
    FFmt: PAVFormatContext;
    FVideo_Stream, FAudio_Stream: PAVStream;
    FHeader_Written: Boolean;
    { ---- encoders ------------------------------------------------------- }
    FVideo_Ctx, FAudio_Ctx: PAVCodecContext;
    FVideo_Frame, FRGB_Frame, FAudio_Frame: PAVFrame;
    FSWR: PSwrContext;
    FSWS: PSwsContext;
    FPkt: PAVPacket;
    FVideo_Pix_Fmt: TAVPixelFormat;
    FAudio_Sample_Fmt: TAVSampleFormat;
    FAudio_Frame_Size: Integer;
    { ---- time line ------------------------------------------------------ }
    FStart_US: Int64;             // av_gettime_relative() at the first frame
    FNext_Video_PTS: Int64;       // in 1/fps units, strictly increasing
    FAudio_PTS: Int64;            // in samples
    FForce_IDR: Boolean;
    { ---- PCM backlog ---------------------------------------------------- }
    FAudio_Buf: PByte;
    FAudio_Buf_Cap, FAudio_Buf_Len: Integer;
    { ---- connection state ---------------------------------------------- }
    FState: TFFMPEG_Pusher_State;
    FConnected: Boolean;
    FAbort: Boolean;
    { Set while an orderly shutdown writes the trailer: a write that fails there
      must not start a reconnect attempt from inside Close. }
    FClosing: Boolean;
    FIOD_Deadline: Int64;
    FCur_Delay_MS: Integer;
    FNext_Attempt_Tick: Cardinal;
    FBroken_Tick: Cardinal;
    FLast_Audio_Resync_US: Int64;
    { ---- statistics ----------------------------------------------------- }
    FStats: TFFMPEG_Pusher_Stats;
    FBytes_Window, FBytes_Window_Start: Int64;
    FNotify: TOn_Pusher_Notify;

    procedure Set_Width(const Value: Integer);
    procedure Set_Height(const Value: Integer);
    procedure Set_FPS(const Value: Integer);
    procedure Set_Video_Bitrate(const Value: Int64);
    procedure Set_Audio_Enabled(const Value: Boolean);
    procedure Set_Audio_Rate(const Value: Integer);
    procedure Set_Audio_Channels(const Value: Integer);
    procedure Set_Audio_Bitrate(const Value: Integer);
    procedure Set_IO_Timeout_MS(const Value: Integer);
    procedure Set_Auto_Reconnect(const Value: Boolean);
    procedure Set_Reconnect_Delay_MS(const Value: Integer);
    procedure Set_Reconnect_Max_Delay_MS(const Value: Integer);
    procedure Set_Reconnect_Give_Up_MS(const Value: Integer);
    procedure Set_Video_Encoder_Hint(const Value: string);
    { Speed preset handed to libx264 / libx265. It is applied after the raw
      encoder hint so it always wins, and before avcodec_open2 so it has an
      effect at all. Use 'ultrafast' when the capture loop has to fit a hard
      per-frame budget on a busy machine, 'fast'/'medium' when picture quality
      matters more than the millisecond cost of one 1080p frame. }
    procedure Set_Video_Preset(const Value: string);
    { Chooses the pixel order the incoming raster is interpreted in. Safe to
      change between frames: sws_getCachedContext rebuilds the scaler when the
      source format no longer matches. }
    procedure Set_Input_Format_RGBA(const Value: Boolean);
    function Input_Pixel_Format: TAVPixelFormat;
    function Input_Pixel_Format_Name: string;

    function Parse_URL: Boolean;
    function Open_Video_Encoder: Boolean;
    function Open_Audio_Encoder: Boolean;
    function Choose_Pixel_Format(const codec: PAVCodec; const want: TAVPixelFormat): TAVPixelFormat;
    function Choose_Sample_Format(const codec: PAVCodec): TAVSampleFormat;
    function Open_Container: Boolean;
    procedure Close_Container(const Write_Trailer: Boolean);
    procedure Close_Encoders;
    function Internal_Open: Boolean;
    procedure Break_Connection(const Reason_: string; const Code: Integer);
    function Try_Reconnect: Boolean;
    function Allow_Reconnect_Now: Boolean;
    function Ensure_Scaler(const SrcWidth, SrcHeight: Integer): Boolean;
    function Encode_Video(raster: TMRaster; const PTS: Int64): Boolean;
    procedure Drain_Video_Packets;
    procedure Drain_Audio_Packets;
    function Write_Packet(pkt: PAVPacket): Boolean;
    procedure Log_Error(const Where_: string; const Code: Integer);
    procedure Append_PCM(p: Pointer; const Samples: Integer);
    procedure Drop_PCM;
    function Encode_Audio_From_PCM: Boolean;
    function Fill_Audio_Frame: Boolean;
    procedure Sync_Audio_Clock;
    procedure Reset_Stats_Internal;
    procedure Notify;
    function Get_State: TFFMPEG_Pusher_State;
    function Get_Connected: Boolean;
    function Get_Stats: TFFMPEG_Pusher_Stats;
    function Get_Last_Error: string;
    function Get_Encoder_Name: string;
    function Get_Audio_Encoder_Name: string;
    function Get_URL: U_String;
    procedure Set_URL(const Value: U_String);
  public
    Critical: TCritical;

    constructor Create(const URL_: U_String); overload;
    { Same, for callers whose URL is already a plain string; FPC's AnsiString
      is not implicitly convertible to U_String and a cast in every demo would
      be noise. }
    constructor Create(const URL_: string); overload;
    constructor Create; overload;
    destructor Destroy; override;

    { Resolves the muxer from the URL, opens the encoders and then the
      container. Returns False with Last_Error set on failure; nothing is left
      half open. Calling it twice is safe - the second call only reopens the
      container when the encoders are already up. }
    function Open: Boolean;
    { Flushes the encoders, writes the trailer and disconnects. Safe to call
      when nothing is open. }
    procedure Close;

    { One video picture. The caller is expected to feed at roughly FPS; frames
      whose time slot has already been used up are dropped and counted, which is
      how the object keeps latency flat on a slow link. Thread safe. }
    function Push_Raster(raster: TMRaster): Boolean; overload;
    { Interleaved signed 16 bit PCM, Samples per channel. Ignored (and counted)
      when audio is disabled or the link is down. Thread safe. }
    function Push_Audio_PCM(p: Pointer; const Samples: Integer): Boolean;
    { Silence for the same purposes - keeps the audio time line alive while the
      producer has no sound to send. }
    function Push_Audio_Silence(const Samples: Integer): Boolean;

    { Asks for an IDR on the next picture, e.g. after a viewer complained. }
    procedure Request_Key_Frame;

    { Clears counters without touching the connection. }
    procedure Reset_Stats;

    { Called by the AVIO interrupt callback; public only because that callback
      is a plain C function and cannot see the private section. }
    function IO_Should_Abort: Boolean;

    property URL: U_String read Get_URL write Set_URL;
    property Muxer_Name: string read FMuxer_Name;
    property URL_Scheme: string read FScheme;
    property State: TFFMPEG_Pusher_State read Get_State;
    property Connected: Boolean read Get_Connected;
    property Stats: TFFMPEG_Pusher_Stats read Get_Stats;
    property Last_Error: string read Get_Last_Error;
    property Encoder_Name: string read Get_Encoder_Name;
    property Audio_Encoder_Name: string read Get_Audio_Encoder_Name;

    property Width: Integer read FWidth write Set_Width;
    property Height: Integer read FHeight write Set_Height;
    property FPS: Integer read FFPS write Set_FPS;
    property GOP_Seconds: Integer read FVideo_GOP_Seconds write FVideo_GOP_Seconds;
    property Video_Bitrate: Int64 read FVideo_Bitrate write Set_Video_Bitrate;
    { AV_CODEC_ID_H264 (default) or AV_CODEC_ID_HEVC. }
    property Video_Codec_ID: TAVCodecID read FVideo_Codec_ID write FVideo_Codec_ID;
    { 'libx264' / 'libx265' / '' for "whatever the build has". Only a hint: an
      encoder this build does not contain falls back to the codec default. }
    property Video_Encoder_Hint: string read FVideo_Encoder_Hint write Set_Video_Encoder_Hint;
    { x264/x265 speed preset: 'ultrafast' ... 'veryslow'. Default 'veryfast',
      which is the usual live-stream compromise. An empty string leaves the
      encoder's own default alone. }
    property Video_Preset: string read FVideo_Preset write Set_Video_Preset;
    { State the pixel order of the rasters handed to Push_Raster.
      False (default) = BGRA, the TBGRAColorEntry memory order, which is what
      RColor(), the raster primitives and every other Z unit produce.
      True = RGBA, for code that builds its TRColor word by hand as
      "r or (g shl 8) or (b shl 16)". Setting the wrong one does not break the
      stream, it only swaps red and blue. }
    property Input_Format_RGBA: Boolean read FInput_Format_RGBA write Set_Input_Format_RGBA;
    property Audio_Enabled: Boolean read FAudio_Enabled write Set_Audio_Enabled;
    property Audio_Rate: Integer read FAudio_Rate write Set_Audio_Rate;
    property Audio_Channels: Integer read FAudio_Channels write Set_Audio_Channels;
    property Audio_Bitrate: Integer read FAudio_Bitrate write Set_Audio_Bitrate;
    property IO_Timeout_MS: Integer read FIO_Timeout_MS write Set_IO_Timeout_MS;
    property Auto_Reconnect: Boolean read FAuto_Reconnect write Set_Auto_Reconnect;
    property Reconnect_Delay_MS: Integer read FReconnect_Delay_MS write Set_Reconnect_Delay_MS;
    property Reconnect_Max_Delay_MS: Integer read FReconnect_Max_Delay_MS write Set_Reconnect_Max_Delay_MS;
    { 0 = retry forever (a camera does exactly that). }
    property Reconnect_Give_Up_MS: Integer read FReconnect_Give_Up_MS write Set_Reconnect_Give_Up_MS;

    property On_Notify: TOn_Pusher_Notify read FNotify write FNotify;
  end;

{ Muxer name FFmpeg should use for a URL, '' when the file name decides.
  Exported because a caller usually wants to show it before opening. }
function FFMPEG_Pusher_Muxer_Of(const URL_: string): string;
{ 'rtmp' / 'rtsp' / 'srt' / 'udp' / 'http' / 'file', lower case. }
function FFMPEG_Pusher_Scheme_Of(const URL_: string): string;
{ True for schemes that need avformat_network_init and a socket timeout. }
function FFMPEG_Pusher_Is_Network(const Scheme: string): Boolean;
{ One line summary, e.g. for a log or a status bar. }
function FFMPEG_Pusher_Stats_Text(const S: TFFMPEG_Pusher_Stats): string;
function FFMPEG_Pusher_State_Text(const S: TFFMPEG_Pusher_State): string;

implementation

type
  { avcodec_get_supported_config() returns an int array terminated by -1. A
    fixed view is used because neither compiler indexes a bare pointer without
    POINTERMATH, and Delphi rejects local types inside a method. }
  TIntList1024 = array [0 .. 1023] of Integer;
  PIntList1024 = ^TIntList1024;

const
  AV_PICTURE_TYPE_NONE_LOCAL = 0;

{ ------------------------------------------------------------------ helpers }

{ UTF-8 view of a Z string. FFmpeg reads every URL and every option value as
  UTF-8 on all platforms; a system code page conversion (BuildAnsiChar) would
  mangle a URL that carries a non Latin stream key. }
function U8(const S: string): UTF8String;
begin
  Result := UTF8String(S);
end;

{ av_opt_set with AV_OPT_SEARCH_CHILDREN: reaches the private option table of
  the encoder (libx264 "preset", libx265 "x265-params", ...). A rejected option
  is reported by name instead of turning into a generic open failure. }
function Pusher_Set_Opt(obj: Pointer; const Name_, Value_: string): Integer;
var
  n8, v8: AnsiString;
begin
  Result := -1;
  if (obj = nil) or (not Assigned(av_opt_set)) then
      exit;
  n8 := AnsiString(Name_);
  v8 := AnsiString(Value_);
  Result := av_opt_set(obj, PAnsiChar(n8), PAnsiChar(v8), AV_OPT_SEARCH_CHILDREN);
end;

procedure Pusher_Dict_Set(var d: PAVDictionary; const Name_, Value_: string);
var
  n8, v8: AnsiString;
begin
  if not Assigned(av_dict_set) then
      exit;
  n8 := AnsiString(Name_);
  v8 := AnsiString(Value_);
  av_dict_set(@d, PAnsiChar(n8), PAnsiChar(v8), 0);
end;

{ av_packet_rescale_ts() is not part of the binding (it is one of the helpers
  the port did not transcribe). Three av_rescale_q() calls are the whole of it,
  and AV_NOPTS_VALUE must stay untouched. }
procedure Pusher_Rescale_Packet(pkt: PAVPacket; const src, dst: TAVRational);
begin
  if (pkt = nil) or (src.num = dst.num) and (src.den = dst.den) then
      exit;
  if pkt^.pts <> AV_NOPTS_VALUE then
      pkt^.pts := av_rescale_q(pkt^.pts, src, dst);
  if pkt^.dts <> AV_NOPTS_VALUE then
      pkt^.dts := av_rescale_q(pkt^.dts, src, dst);
  if pkt^.duration > 0 then
      pkt^.duration := av_rescale_q(pkt^.duration, src, dst);
end;

function FFMPEG_Pusher_Scheme_Of(const URL_: string): string;
var
  i: Integer;
begin
  Result := '';
  i := Pos('://', URL_);
  if i <= 1 then
    begin
      { A bare path is a file target. }
      Result := 'file';
      exit;
    end;
  Result := LowerCase(Copy(URL_, 1, i - 1));
  { rtmps / rtsps / http(s) all resolve to the same family. }
  if Result = 'rtmps' then
      Result := 'rtmp'
  else if Result = 'rtsps' then
      Result := 'rtsp';
end;

function FFMPEG_Pusher_Muxer_Of(const URL_: string): string;
var
  s: string;
begin
  s := FFMPEG_Pusher_Scheme_Of(URL_);
  if (s = 'rtmp') or (s = 'rtmpt') then
      Result := 'flv'
  else if s = 'rtsp' then
      Result := 'rtsp'
  else if (s = 'srt') or (s = 'udp') or (s = 'rtp') or (s = 'mpegts') then
      Result := 'mpegts'
  else
      Result := ''; // let the file name decide (.mp4 / .mkv / .flv / .ts)
end;

function FFMPEG_Pusher_Is_Network(const Scheme: string): Boolean;
begin
  Result := (Scheme = 'rtmp') or (Scheme = 'rtsp') or (Scheme = 'srt') or
    (Scheme = 'udp') or (Scheme = 'rtp') or (Scheme = 'http') or
    (Scheme = 'https') or (Scheme = 'ftp');
end;

function FFMPEG_Pusher_State_Text(const S: TFFMPEG_Pusher_State): string;
begin
  case S of
    pus_Waiting: Result := 'waiting';
    pus_Closed: Result := 'closed';
    pus_Connecting: Result := 'connecting';
    pus_Streaming: Result := 'streaming';
    pus_Reconnecting: Result := 'reconnecting';
    pus_Failed: Result := 'failed';
  else
    Result := 'unknown';
  end;
end;

function FFMPEG_Pusher_Stats_Text(const S: TFFMPEG_Pusher_Stats): string;
begin
  Result := Format('%s %dx%d@%.0f %s, %.1f s, frames %d/%d drop %d, audio %d, ' +
    'key %d, %.0f kB, %.0f kB/s, connect %d (fail %d, reconnect %d), write err %d',
    [FFMPEG_Pusher_State_Text(S.State), S.Width, S.Height, S.FPS, S.Video_Encoder,
    S.Live_Seconds, S.Frames_Encoded, S.Frames_Pushed, S.Frames_Dropped,
    S.Audio_Packets, S.Key_Frames, S.Bytes_Sent / 1024, S.Video_KBps,
    S.Connect_Count, S.Connect_Failed, S.Reconnect_Count, S.Write_Errors]);
  if S.Last_Error <> '' then
      Result := Result + ', last error: ' + S.Last_Error;
end;

{ The AVIO watchdog. Returning 1 makes libav abort the blocking call it is in
  and report AVERROR_EXIT, which every path below treats as a plain failure. }
function FFMPEG_Pusher_Interrupt_Callback(opaque: Pointer): Integer; cdecl;
var
  p: TFFMPEG_Pusher;
begin
  Result := 0;
  p := TFFMPEG_Pusher(opaque);
  if p = nil then
      exit;
  try
      if p.IO_Should_Abort then
          Result := 1;
  except
    { A callback that raises into libav would be undefined behaviour. }
    Result := 1;
  end;
end;

{ ------------------------------------------------------------- construction }

constructor TFFMPEG_Pusher.Create;
begin
  Create(U_String(''));
end;

constructor TFFMPEG_Pusher.Create(const URL_: string);
begin
  Create(U_String(URL_));
end;

constructor TFFMPEG_Pusher.Create(const URL_: U_String);
begin
  inherited Create;
  Critical := TCritical.Create(ClassName + '.Critical');
  FURL := URL_;

  FWidth := C_Pusher_Width;
  FHeight := C_Pusher_Height;
  FFPS := C_Pusher_FPS;
  FVideo_GOP_Seconds := C_Pusher_GOP_Seconds;
  FVideo_Bitrate := C_Pusher_Video_Bitrate;
  FVideo_Codec_ID := AV_CODEC_ID_H264;
  FVideo_Encoder_Hint := '';
  FVideo_Preset := 'veryfast';
  FInput_Format_RGBA := False;
  FAudio_Enabled := True;
  FAudio_Rate := C_Pusher_Audio_Rate;
  FAudio_Channels := C_Pusher_Audio_Channels;
  FAudio_Bitrate := C_Pusher_Audio_Bitrate;
  FIO_Timeout_MS := C_Pusher_IO_Timeout_MS;
  FAuto_Reconnect := True;
  FReconnect_Delay_MS := C_Pusher_Reconnect_Delay_MS;
  FReconnect_Max_Delay_MS := C_Pusher_Reconnect_Max_Delay_MS;
  FReconnect_Give_Up_MS := 0;

  FFmt := nil;
  FVideo_Stream := nil;
  FAudio_Stream := nil;


  FVideo_Ctx := nil;
  FAudio_Ctx := nil;
  FVideo_Frame := nil;
  FRGB_Frame := nil;
  FAudio_Frame := nil;
  FSWR := nil;
  FSWS := nil;
  FPkt := nil;
  FVideo_Pix_Fmt := AV_PIX_FMT_YUV420P;
  FAudio_Sample_Fmt := AV_SAMPLE_FMT_FLTP;
  FAudio_Frame_Size := 1024;
  FAudio_Buf := nil;
  FAudio_Buf_Cap := 0;
  FAudio_Buf_Len := 0;
  FHeader_Written := False;
  FConnected := False;
  FAbort := False;
  FClosing := False;
  FIOD_Deadline := 0;
  FCur_Delay_MS := C_Pusher_Reconnect_Delay_MS;
  FNext_Attempt_Tick := 0;
  FBroken_Tick := 0;
  FLast_Audio_Resync_US := 0;
  FStart_US := 0;
  FNext_Video_PTS := 0;
  FAudio_PTS := 0;
  FForce_IDR := True; // the first picture of a session is always an IDR
  FState := pus_Waiting;
  FNotify := nil;
  Parse_URL;
  Reset_Stats_Internal;
end;

destructor TFFMPEG_Pusher.Destroy;
begin
  Close;
  if FAudio_Buf <> nil then
    begin
      FreeMemory(FAudio_Buf);
      FAudio_Buf := nil;
    end;
  DisposeObject(Critical);
  inherited Destroy;
end;

procedure TFFMPEG_Pusher.Reset_Stats_Internal;
begin
  { Field by field on purpose: TFFMPEG_Pusher_Stats owns two strings, and a
    FillChar() over a record with managed fields would leak them (and make the
    next assignment write through a dangling reference). }
  FStats.State := FState;
  FStats.Connected := FConnected;
  FStats.Live_Seconds := 0;
  FStats.Frames_Pushed := 0;
  FStats.Frames_Encoded := 0;
  FStats.Frames_Dropped := 0;
  FStats.Video_Packets := 0;
  FStats.Audio_Packets := 0;
  FStats.Audio_Samples := 0;
  FStats.Audio_Dropped := 0;
  FStats.Key_Frames := 0;
  FStats.Bytes_Sent := 0;
  FStats.Packet_Bytes := 0;
  FStats.Connect_Count := 0;
  FStats.Connect_Failed := 0;
  FStats.Reconnect_Count := 0;
  FStats.Write_Errors := 0;
  FStats.Last_Error := '';
  FStats.Last_Error_Code := 0;
  FStats.Width := FWidth;
  FStats.Height := FHeight;
  FStats.FPS := FFPS;
  FStats.Video_KBps := 0;
  { The encoder names describe the object, not the session: keep them so a
    Reset_Stats during streaming does not blank the status line. }
  FBytes_Window := 0;
  FBytes_Window_Start := av_gettime_relative();
end;

procedure TFFMPEG_Pusher.Reset_Stats;
begin
  Critical.Acquire;
  try
      Reset_Stats_Internal;
      FStats.Connected := FConnected;
      FStats.State := FState;
  finally
      Critical.Release;
  end;
end;

procedure TFFMPEG_Pusher.Notify;
begin
  if Assigned(FNotify) then
    try
        FNotify(Self);
    except
      { A user callback must never take the publisher down. }
    end;
end;

{ ------------------------------------------------------------- properties }

procedure TFFMPEG_Pusher.Set_URL(const Value: U_String);
begin
  if FConnected then
      raise Exception.Create('Z.FFMPEG.Pusher: change the URL only while closed');
  FURL := Value;
  Parse_URL;
end;

procedure TFFMPEG_Pusher.Set_Width(const Value: Integer);
begin
  if Value > 0 then
      FWidth := Value and not 1; // 4:2:0 wants an even width
end;

procedure TFFMPEG_Pusher.Set_Height(const Value: Integer);
begin
  if Value > 0 then
      FHeight := Value and not 1;
end;

procedure TFFMPEG_Pusher.Set_FPS(const Value: Integer);
begin
  if Value > 0 then
      FFPS := Value;
end;

procedure TFFMPEG_Pusher.Set_Video_Bitrate(const Value: Int64);
begin
  if Value > 0 then
      FVideo_Bitrate := Value;
end;

procedure TFFMPEG_Pusher.Set_Audio_Enabled(const Value: Boolean);
begin
  if FConnected then
      FAudio_Enabled := Value // takes effect on the next Open
  else
      FAudio_Enabled := Value;
end;

procedure TFFMPEG_Pusher.Set_Audio_Rate(const Value: Integer);
begin
  if Value >= 8000 then
      FAudio_Rate := Value;
end;

procedure TFFMPEG_Pusher.Set_Audio_Channels(const Value: Integer);
begin
  if (Value = 1) or (Value = 2) then
      FAudio_Channels := Value;
end;

procedure TFFMPEG_Pusher.Set_Audio_Bitrate(const Value: Integer);
begin
  if Value > 0 then
      FAudio_Bitrate := Value;
end;

procedure TFFMPEG_Pusher.Set_IO_Timeout_MS(const Value: Integer);
begin
  if Value >= 500 then
      FIO_Timeout_MS := Value;
end;

procedure TFFMPEG_Pusher.Set_Auto_Reconnect(const Value: Boolean);
begin
  FAuto_Reconnect := Value;
end;

procedure TFFMPEG_Pusher.Set_Reconnect_Delay_MS(const Value: Integer);
begin
  if Value >= 50 then
      FReconnect_Delay_MS := Value;
end;

procedure TFFMPEG_Pusher.Set_Reconnect_Max_Delay_MS(const Value: Integer);
begin
  if Value >= 100 then
      FReconnect_Max_Delay_MS := Value;
end;

procedure TFFMPEG_Pusher.Set_Reconnect_Give_Up_MS(const Value: Integer);
begin
  if Value >= 0 then
      FReconnect_Give_Up_MS := Value;
end;

procedure TFFMPEG_Pusher.Set_Video_Encoder_Hint(const Value: string);
begin
  FVideo_Encoder_Hint := Value;
end;

procedure TFFMPEG_Pusher.Set_Video_Preset(const Value: string);
begin
  { Only the presets the encoders actually know are accepted; anything else
    would make avcodec_open2 fail and take the whole stream down. }
  if (Value = '') or (Value = 'ultrafast') or (Value = 'superfast') or
     (Value = 'veryfast') or (Value = 'faster') or (Value = 'fast') or
     (Value = 'medium') or (Value = 'slow') or (Value = 'slower') or
     (Value = 'veryslow') or (Value = 'placebo') then
      FVideo_Preset := Value;
end;

procedure TFFMPEG_Pusher.Set_Input_Format_RGBA(const Value: Boolean);
begin
  { No scaler reset needed: Ensure_Scaler() goes through sws_getCachedContext,
    which notices the changed source format and rebuilds on the next frame. }
  FInput_Format_RGBA := Value;
end;

function TFFMPEG_Pusher.Input_Pixel_Format: TAVPixelFormat;
begin
  if FInput_Format_RGBA then
      Result := AV_PIX_FMT_RGBA
  else
      Result := AV_PIX_FMT_BGRA;
end;

function TFFMPEG_Pusher.Input_Pixel_Format_Name: string;
begin
  if FInput_Format_RGBA then
      Result := 'RGBA'
  else
      Result := 'BGRA';
end;

function TFFMPEG_Pusher.Get_URL: U_String;
begin
  Result := FURL;
end;

function TFFMPEG_Pusher.Get_State: TFFMPEG_Pusher_State;
begin
  Result := FState;
end;

function TFFMPEG_Pusher.Get_Connected: Boolean;
begin
  Result := FConnected;
end;

function TFFMPEG_Pusher.Get_Last_Error: string;
begin
  Result := FStats.Last_Error;
end;

function TFFMPEG_Pusher.Get_Encoder_Name: string;
begin
  Result := FStats.Video_Encoder;
end;

function TFFMPEG_Pusher.Get_Audio_Encoder_Name: string;
begin
  Result := FStats.Audio_Encoder;
end;

function TFFMPEG_Pusher.Get_Stats: TFFMPEG_Pusher_Stats;
var
  now_us, dt: Int64;
begin
  Critical.Acquire;
  try
      { Measure the throughput here instead of in the write path: the caller
        polls Stats at its own rate and a per-packet division would cost more
        than the measurement is worth. }
      now_us := av_gettime_relative();
      dt := now_us - FBytes_Window_Start;
      if dt >= 1000000 then
        begin
          FStats.Video_KBps := FBytes_Window / 1024 * 1000000 / dt;
          FBytes_Window := 0;
          FBytes_Window_Start := now_us;
        end;
      if FStart_US > 0 then
          FStats.Live_Seconds := (now_us - FStart_US) / 1000000;
      { When FStart_US is zero the session is over and Live_Seconds already
        holds the duration Close() froze; overwriting it with zero here is what
        made every post-close reading of Stats lose the session length. }
      FStats.State := FState;
      FStats.Connected := FConnected;
      FStats.Width := FWidth;
      FStats.Height := FHeight;
      FStats.FPS := FFPS;
      Result := FStats;
  finally
      Critical.Release;
  end;
end;

function TFFMPEG_Pusher.IO_Should_Abort: Boolean;
begin
  Result := False;
  if FAbort then
      exit(True);
  if FIOD_Deadline > 0 then
    begin
      if Assigned(av_gettime_relative) then
        begin
          if av_gettime_relative() > FIOD_Deadline then
              exit(True);
        end
      else
        begin
          { Without av_gettime_relative the deadline cannot be enforced; the
            honest answer is "not yet", never "abort always". }
        end;
    end;
end;

{ ------------------------------------------------------------------ config }

function TFFMPEG_Pusher.Parse_URL: Boolean;
begin
  FScheme := FFMPEG_Pusher_Scheme_Of(FURL.Text);
  FMuxer_Name := FFMPEG_Pusher_Muxer_Of(FURL.Text);
  Result := Trim(FURL.Text) <> '';
  if not Result then
      DoStatus('Z.FFMPEG.Pusher: empty URL');
end;

{ ---------------------------------------------------------------- encoders }

function TFFMPEG_Pusher.Choose_Pixel_Format(const codec: PAVCodec; const want: TAVPixelFormat): TAVPixelFormat;
var
  cfg: Pointer;
  num, i: Integer;
  lst: PIntList1024;
begin
  Result := want;
  if (codec = nil) or (not Assigned(avcodec_get_supported_config)) then
      exit;
  cfg := nil;
  num := 0;
  if avcodec_get_supported_config(nil, codec, AV_CODEC_CONFIG_PIX_FORMAT, 0, @cfg, @num) <> 0 then
      exit;
  if (cfg = nil) or (num <= 0) then
      exit;
  if num > 1024 then
      num := 1024;
  lst := PIntList1024(cfg);
  for i := 0 to num - 1 do
    if lst^[i] = Ord(want) then
        exit;
  // The requested format is not supported: take the one every viewer can
  // decode, then anything the encoder offers.
  for i := 0 to num - 1 do
    if lst^[i] = Ord(AV_PIX_FMT_YUV420P) then
      begin
        Result := AV_PIX_FMT_YUV420P;
        DoStatus('Z.FFMPEG.Pusher: %s does not take pix_fmt %d, using yuv420p',
          [string(AnsiString(codec^.name)), Ord(want)]);
        exit;
      end;
  Result := TAVPixelFormat(lst^[0]);
  DoStatus('Z.FFMPEG.Pusher: %s does not take pix_fmt %d, using %d',
    [string(AnsiString(codec^.name)), Ord(want), Ord(Result)]);
end;

function TFFMPEG_Pusher.Choose_Sample_Format(const codec: PAVCodec): TAVSampleFormat;
var
  cfg: Pointer;
  num, i: Integer;
  lst: PIntList1024;
begin
  Result := AV_SAMPLE_FMT_FLTP;
  if (codec = nil) or (not Assigned(avcodec_get_supported_config)) then
      exit;
  cfg := nil;
  num := 0;
  if avcodec_get_supported_config(nil, codec, AV_CODEC_CONFIG_SAMPLE_FORMAT, 0, @cfg, @num) <> 0 then
      exit;
  if (cfg = nil) or (num <= 0) then
      exit;
  if num > 1024 then
      num := 1024;
  lst := PIntList1024(cfg);
  for i := 0 to num - 1 do
    if lst^[i] = Ord(AV_SAMPLE_FMT_FLTP) then
        exit;
  for i := 0 to num - 1 do
    if lst^[i] = Ord(AV_SAMPLE_FMT_S16) then
      begin
        Result := AV_SAMPLE_FMT_S16;
        DoStatus('Z.FFMPEG.Pusher: %s does not take fltp, using s16',
          [string(AnsiString(codec^.name))]);
        exit;
      end;
  Result := TAVSampleFormat(lst^[0]);
end;

function TFFMPEG_Pusher.Open_Video_Encoder: Boolean;
var
  codec: PAVCodec;
  hint8: AnsiString;
  r, w_, h_, gop: Integer;
begin
  Result := False;
  if not FFMPEGOK then
    begin
      FStats.Last_Error := 'FFmpeg is not loaded';
      DoStatus('Z.FFMPEG.Pusher: %s', [FStats.Last_Error]);
      exit;
    end;

  { A hint is a request; an encoder this build does not contain is not an
    error, the codec default takes over. }
  codec := nil;
  if FVideo_Encoder_Hint <> '' then
    begin
      hint8 := AnsiString(FVideo_Encoder_Hint);
      codec := avcodec_find_encoder_by_name(PAnsiChar(hint8));
      if codec = nil then
          DoStatus('Z.FFMPEG.Pusher: encoder %s is not in this build, using the default of codec %d',
          [FVideo_Encoder_Hint, Ord(FVideo_Codec_ID)]);
    end;
  if codec = nil then
      codec := avcodec_find_encoder(FVideo_Codec_ID);
  if codec = nil then
    begin
      FStats.Last_Error := Format('no encoder for codec %d', [Ord(FVideo_Codec_ID)]);
      DoStatus('Z.FFMPEG.Pusher: %s', [FStats.Last_Error]);
      exit;
    end;

  w_ := FWidth - (FWidth mod 2);
  h_ := FHeight - (FHeight mod 2);
  if (w_ <= 0) or (h_ <= 0) then
    begin
      FStats.Last_Error := Format('invalid size %dx%d', [FWidth, FHeight]);
      exit;
    end;

  FVideo_Ctx := avcodec_alloc_context3(codec);
  if FVideo_Ctx = nil then
    begin
      FStats.Last_Error := 'avcodec_alloc_context3(video) failed';
      exit;
    end;

  FVideo_Pix_Fmt := Choose_Pixel_Format(codec, AV_PIX_FMT_YUV420P);
  FVideo_Ctx^.width := w_;
  FVideo_Ctx^.height := h_;
  FVideo_Ctx^.time_base.num := 1;
  FVideo_Ctx^.time_base.den := FFPS;
  FVideo_Ctx^.framerate.num := FFPS;
  FVideo_Ctx^.framerate.den := 1;
  FVideo_Ctx^.pix_fmt := FVideo_Pix_Fmt;
  FVideo_Ctx^.bit_rate := FVideo_Bitrate;
  { CBR-ish rate control. rc_buffer_size of one second gives a stable bit rate
    without the latency a longer buffer would add. }
  FVideo_Ctx^.rc_max_rate := FVideo_Bitrate;
  FVideo_Ctx^.rc_min_rate := 0;
  FVideo_Ctx^.rc_buffer_size := FVideo_Bitrate;
  FVideo_Ctx^.gop_size := FFPS * FVideo_GOP_Seconds;
  FVideo_Ctx^.max_b_frames := 0;   // live: no reordering
  FVideo_Ctx^.qmin := 2;
  FVideo_Ctx^.qmax := 31;
  { flv / mp4 / mpegts all want the parameter sets inside the container. }
  FVideo_Ctx^.flags := FVideo_Ctx^.flags or AV_CODEC_FLAG_GLOBAL_HEADER;

  { Encoder private options. A backend that does not know one of these answers
    with an error and is not disturbed by it. }
  { An empty preset means "let the encoder decide"; a backend that does not
    know one of these options answers with an error and is not disturbed. }
  if FVideo_Preset <> '' then
      Pusher_Set_Opt(FVideo_Ctx, 'preset', FVideo_Preset);
  Pusher_Set_Opt(FVideo_Ctx, 'tune', 'zerolatency');
  Pusher_Set_Opt(FVideo_Ctx, 'profile', 'main');
  Pusher_Set_Opt(FVideo_Ctx, 'rc-lookahead', '0');
  Pusher_Set_Opt(FVideo_Ctx, 'scenecut', '0');

  r := avcodec_open2(FVideo_Ctx, codec, nil);
  if r < 0 then
    begin
      Log_Error('avcodec_open2(video)', r);
      avcodec_free_context(@FVideo_Ctx);
      exit;
    end;

  FStats.Video_Encoder := string(AnsiString(codec^.name));

  FVideo_Frame := av_frame_alloc();
  FRGB_Frame := av_frame_alloc();
  if (FVideo_Frame = nil) or (FRGB_Frame = nil) then
    begin
      FStats.Last_Error := 'av_frame_alloc(video) failed';
      Close_Encoders;
      exit;
    end;
  FVideo_Frame^.format := Ord(FVideo_Pix_Fmt);
  FVideo_Frame^.width := FVideo_Ctx^.width;
  FVideo_Frame^.height := FVideo_Ctx^.height;
  r := av_frame_get_buffer(FVideo_Frame, 32);
  if r < 0 then
    begin
      Log_Error('av_frame_get_buffer(video)', r);
      Close_Encoders;
      exit;
    end;

  { Descriptor only: data[0] is pointed at the caller's raster for the duration
    of one sws_scale() call, no buffer is ever allocated for it. }
  FRGB_Frame^.format := Ord(Input_Pixel_Format);
  FRGB_Frame^.width := FVideo_Ctx^.width;
  FRGB_Frame^.height := FVideo_Ctx^.height;

  if not Assigned(FPkt) then
    begin
      FPkt := av_packet_alloc();
      if FPkt = nil then
        begin
          FStats.Last_Error := 'av_packet_alloc failed';
          Close_Encoders;
          exit;
        end;
    end;

  gop := FVideo_Ctx^.gop_size;
  DoStatus('Z.FFMPEG.Pusher: video encoder %s, %dx%d, %d fps, gop %d, %d bit/s, pix_fmt %d',
    [FStats.Video_Encoder, w_, h_, FFPS, gop, FVideo_Bitrate, Ord(FVideo_Pix_Fmt)]);
  Result := True;
end;

function TFFMPEG_Pusher.Open_Audio_Encoder: Boolean;
var
  codec: PAVCodec;
  r: Integer;
  out_layout, in_layout: TAVChannelLayout;
begin
  Result := False;
  if not FAudio_Enabled then
      exit(True);

  codec := avcodec_find_encoder(AV_CODEC_ID_AAC);
  if codec = nil then
    begin
      { Not fatal: a video only feed is a perfectly valid stream. }
      DoStatus('Z.FFMPEG.Pusher: this build has no AAC encoder, publishing video only');
      FAudio_Enabled := False;
      exit(True);
    end;

  FAudio_Ctx := avcodec_alloc_context3(codec);
  if FAudio_Ctx = nil then
    begin
      FStats.Last_Error := 'avcodec_alloc_context3(audio) failed';
      exit;
    end;

  FAudio_Sample_Fmt := Choose_Sample_Format(codec);
  FAudio_Ctx^.sample_fmt := FAudio_Sample_Fmt;
  FAudio_Ctx^.sample_rate := FAudio_Rate;
  FAudio_Ctx^.time_base.num := 1;
  FAudio_Ctx^.time_base.den := FAudio_Rate;
  FAudio_Ctx^.bit_rate := FAudio_Bitrate;
  FAudio_Ctx^.profile := AV_PROFILE_AAC_LOW;
  FAudio_Ctx^.flags := FAudio_Ctx^.flags or AV_CODEC_FLAG_GLOBAL_HEADER;
  av_channel_layout_default(@FAudio_Ctx^.ch_layout, FAudio_Channels);

  r := avcodec_open2(FAudio_Ctx, codec, nil);
  if r < 0 then
    begin
      Log_Error('avcodec_open2(audio)', r);
      avcodec_free_context(@FAudio_Ctx);
      { Video only beats "nothing published". }
      FAudio_Enabled := False;
      DoStatus('Z.FFMPEG.Pusher: audio encoder refused to open, publishing video only');
      exit(True);
    end;

  FStats.Audio_Encoder := string(AnsiString(codec^.name));
  FAudio_Frame_Size := FAudio_Ctx^.frame_size;
  if FAudio_Frame_Size <= 0 then
      FAudio_Frame_Size := 1024;

  { The caller feeds interleaved S16; the encoder wants the format the codec
    chose (planar float for the native AAC encoder). Same rate, same layout,
    only the sample format changes - no rate conversion, no clock drift. }
  FAudio_Frame := av_frame_alloc();
  if FAudio_Frame = nil then
    begin
      FStats.Last_Error := 'av_frame_alloc(audio) failed';
      Close_Encoders;
      exit;
    end;
  FAudio_Frame^.format := Ord(FAudio_Sample_Fmt);
  FAudio_Frame^.sample_rate := FAudio_Rate;
  FAudio_Frame^.nb_samples := FAudio_Frame_Size;
  av_channel_layout_default(@FAudio_Frame^.ch_layout, FAudio_Channels);
  r := av_frame_get_buffer(FAudio_Frame, 0);
  if r < 0 then
    begin
      Log_Error('av_frame_get_buffer(audio)', r);
      Close_Encoders;
      exit;
    end;

  FillChar(out_layout, SizeOf(out_layout), 0);
  FillChar(in_layout, SizeOf(in_layout), 0);
  av_channel_layout_default(@out_layout, FAudio_Channels);
  av_channel_layout_default(@in_layout, FAudio_Channels);
  r := swr_alloc_set_opts2(@FSWR, @out_layout, FAudio_Sample_Fmt, FAudio_Rate,
    @in_layout, AV_SAMPLE_FMT_S16, FAudio_Rate, 0, nil);
  if (r < 0) or (FSWR = nil) then
    begin
      Log_Error('swr_alloc_set_opts2', r);
      Close_Encoders;
      exit;
    end;
  r := swr_init(FSWR);
  if r < 0 then
    begin
      Log_Error('swr_init', r);
      Close_Encoders;
      exit;
    end;

  DoStatus('Z.FFMPEG.Pusher: audio encoder %s, %d Hz, %d ch, %d bit/s, frame %d samples, sample_fmt %d',
    [FStats.Audio_Encoder, FAudio_Rate, FAudio_Channels, FAudio_Bitrate,
    FAudio_Frame_Size, Ord(FAudio_Sample_Fmt)]);
  Result := True;
end;

{ --------------------------------------------------------------- container }

function TFFMPEG_Pusher.Open_Container: Boolean;
var
  url8, mux8: AnsiString;
  mux_ptr: PAnsiChar;
  opts: PAVDictionary;
  r, Audio_Index: Integer;
begin
  Result := False;
  if FVideo_Ctx = nil then
    begin
      FStats.Last_Error := 'video encoder is not open';
      exit;
    end;

  url8 := U8(FURL.Text);
  mux8 := AnsiString(FMuxer_Name);
  { nil, not '': an empty format name is "unknown format", nil is "decide from
    the URL", which is what a local .mp4 / .flv / .ts target needs. }
  if FMuxer_Name = '' then
      mux_ptr := nil
  else
      mux_ptr := PAnsiChar(mux8);

  r := avformat_alloc_output_context2(@FFmt, nil, mux_ptr, PAnsiChar(url8));
  if (r < 0) or (FFmt = nil) or (FFmt^.oformat = nil) then
    begin
      FStats.Last_Error := Format('no muxer for %s (%s)', [FURL.Text, FMuxer_Name]);
      DoStatus('Z.FFMPEG.Pusher: %s: %s', [FStats.Last_Error, av_err2str(r)]);
      Close_Container(False);
      exit;
    end;

  DoStatus('Z.FFMPEG.Pusher: muxer %s for %s', [string(AnsiString(FFmt^.oformat^.name)), FURL.Text]);

  { The watchdog has to exist before the first blocking call. }
  FAbort := False;
  FIOD_Deadline := av_gettime_relative() + Int64(FIO_Timeout_MS) * 1000;
  FFmt^.interrupt_callback.callback := @FFMPEG_Pusher_Interrupt_Callback;
  FFmt^.interrupt_callback.opaque := Self;
  { One second of interleaving is enough for live A/V and bounds the latency of
    a muxer that would otherwise hold packets for ten. }
  FFmt^.max_interleave_delta := 1000000;
  FFmt^.flags := FFmt^.flags or AVFMT_FLAG_FLUSH_PACKETS;

  FVideo_Stream := avformat_new_stream(FFmt, nil);
  if FVideo_Stream = nil then
    begin
      FStats.Last_Error := 'avformat_new_stream(video) failed';
      Close_Container(False);
      exit;
    end;
  FVideo_Stream^.id := 0;
  FVideo_Stream^.time_base := FVideo_Ctx^.time_base;
  FVideo_Stream^.avg_frame_rate.num := FFPS;
  FVideo_Stream^.avg_frame_rate.den := 1;
  r := avcodec_parameters_from_context(FVideo_Stream^.codecpar, FVideo_Ctx);
  if r < 0 then
    begin
      Log_Error('avcodec_parameters_from_context(video)', r);
      Close_Container(False);
      exit;
    end;

  if FAudio_Enabled and (FAudio_Ctx <> nil) then
    begin
      FAudio_Stream := avformat_new_stream(FFmt, nil);
      if FAudio_Stream = nil then
        begin
          FStats.Last_Error := 'avformat_new_stream(audio) failed';
          Close_Container(False);
          exit;
        end;
      FAudio_Stream^.id := 1;
      FAudio_Stream^.time_base := FAudio_Ctx^.time_base;
      r := avcodec_parameters_from_context(FAudio_Stream^.codecpar, FAudio_Ctx);
      if r < 0 then
        begin
          Log_Error('avcodec_parameters_from_context(audio)', r);
          Close_Container(False);
          exit;
        end;
    end
  else
      FAudio_Stream := nil;

  { Protocol options. rw_timeout covers the socket level, rtsp_transport keeps
    RTSP off UDP (a field network drops UDP far more often than TCP), and
    tcp_nodelay removes the 40 ms Nagle delay that a live feed cannot afford.

    'timeout' is deliberately NOT set: the rtmp protocol reads it as "seconds to
    wait for an incoming connection", so a value in microseconds makes the
    handshake block for days, and a value in seconds would be a different
    meaning than everywhere else. rw_timeout plus the interrupt callback give
    the same protection without the trap. }
  opts := nil;
  Pusher_Dict_Set(opts, 'rw_timeout', IntToStr(Int64(FIO_Timeout_MS) * 1000));
  if FFMPEG_Pusher_Is_Network(FScheme) then
      Pusher_Dict_Set(opts, 'tcp_nodelay', '1');
  if FScheme = 'rtsp' then
    begin
      Pusher_Dict_Set(opts, 'rtsp_transport', 'tcp');
      Pusher_Dict_Set(opts, 'rtsp_flags', 'prefer_tcp');
    end
  else if FScheme = 'rtmp' then
    begin
      { Live publishing: the server must not wait for a file length. }
      Pusher_Dict_Set(opts, 'rtmp_live', 'live');
    end;

  if (FFmt^.oformat^.flags and AVFMT_NOFILE) = 0 then
    begin
      FFmt^.pb := nil;
      r := avio_open2(@FFmt^.pb, PAnsiChar(url8), AVIO_FLAG_WRITE,
        @FFmt^.interrupt_callback, @opts);
      if (r < 0) or (FFmt^.pb = nil) then
        begin
          Log_Error('avio_open2 ' + FURL.Text, r);
          if opts <> nil then
              av_dict_free(@opts);
          Close_Container(False);
          exit;
        end;
    end;
  if opts <> nil then
      av_dict_free(@opts);

  { The header blocks as well (RTSP does a handshake, RTMP an AMF exchange). }
  FIOD_Deadline := av_gettime_relative() + Int64(FIO_Timeout_MS) * 1000;
  r := avformat_write_header(FFmt, nil);
  if r < 0 then
    begin
      Log_Error('avformat_write_header', r);
      Close_Container(False);
      exit;
    end;

  FHeader_Written := True;
  FConnected := True;
  FState := pus_Streaming;
  Inc(FStats.Connect_Count);
  { A successful connect clears the error left by the failed attempt before it:
    the status line must describe the present, not the history. }
  FStats.Last_Error := '';
  FStats.Last_Error_Code := 0;
  FCur_Delay_MS := FReconnect_Delay_MS;
  FNext_Attempt_Tick := 0;
  { The encoders are never restarted on a reconnect, so the bit rates and the
    time line continue; only the first picture has to be an IDR again. }
  FForce_IDR := True;
  if FStart_US = 0 then
      FStart_US := av_gettime_relative();
  FBroken_Tick := 0;

  { Audio_Index is computed with an explicit branch on purpose: IfThen() is a
    normal function call, so both of its arguments are evaluated. Writing
    IfThen(FAudio_Stream <> nil, FAudio_Stream^.index, -1) dereferences a nil
    pointer whenever audio is disabled, which crashed every video-only stream
    right after the connection had been established. }
  if FAudio_Stream <> nil then
      Audio_Index := FAudio_Stream^.index
  else
      Audio_Index := -1;

  DoStatus('Z.FFMPEG.Pusher: connected to %s (streams %d, video=%d, audio=%d)',
    [FURL.Text, FFmt^.nb_streams, FVideo_Stream^.index, Audio_Index]);
  Result := True;
end;

procedure TFFMPEG_Pusher.Close_Container(const Write_Trailer: Boolean);
var
  r: Integer;
begin
  if FFmt = nil then
    begin
      FHeader_Written := False;
      FConnected := False;
      FVideo_Stream := nil;
      FAudio_Stream := nil;
      exit;
    end;

  FIOD_Deadline := av_gettime_relative() + Int64(FIO_Timeout_MS) * 1000;
  if Write_Trailer and FHeader_Written then
    begin
      { Drain both encoders first: the pictures still inside them belong to the
        stream, and a trailer written before them would end the file early. }
      if FVideo_Ctx <> nil then
        begin
          r := avcodec_send_frame(FVideo_Ctx, nil);
          if r >= 0 then
              Drain_Video_Packets;
        end;
      if (FAudio_Ctx <> nil) and FHeader_Written then
        begin
          r := avcodec_send_frame(FAudio_Ctx, nil);
          if r >= 0 then
              Drain_Audio_Packets;
        end;
      if FHeader_Written then
        begin
          r := av_write_trailer(FFmt);
          if r < 0 then
              DoStatus('Z.FFMPEG.Pusher: av_write_trailer: %s', [av_err2str(r)]);
        end;
    end;

  if (FFmt^.pb <> nil) and ((FFmt^.oformat^.flags and AVFMT_NOFILE) = 0) then
    begin
      avio_close(FFmt^.pb);
      FFmt^.pb := nil;
    end;
  avformat_free_context(FFmt);
  FFmt := nil;
  FVideo_Stream := nil;
  FAudio_Stream := nil;
  FHeader_Written := False;
  FConnected := False;
end;

procedure TFFMPEG_Pusher.Close_Encoders;
begin
  if FSWR <> nil then
    begin
      swr_free(@FSWR);
      FSWR := nil;
    end;
  if FSWS <> nil then
    begin
      sws_freeContext(FSWS);
      FSWS := nil;
    end;
  if FAudio_Frame <> nil then
    begin
      av_frame_free(@FAudio_Frame);
      FAudio_Frame := nil;
    end;
  if FRGB_Frame <> nil then
    begin
      av_frame_free(@FRGB_Frame);
      FRGB_Frame := nil;
    end;
  if FVideo_Frame <> nil then
    begin
      av_frame_free(@FVideo_Frame);
      FVideo_Frame := nil;
    end;
  if FPkt <> nil then
    begin
      av_packet_free(@FPkt);
      FPkt := nil;
    end;
  if FAudio_Ctx <> nil then
    begin
      avcodec_free_context(@FAudio_Ctx);
      FAudio_Ctx := nil;
    end;
  if FVideo_Ctx <> nil then
    begin
      avcodec_free_context(@FVideo_Ctx);
      FVideo_Ctx := nil;
    end;


end;

{ --------------------------------------------------------------------- open }

function TFFMPEG_Pusher.Internal_Open: Boolean;
var
  r: Integer;
begin
  Result := False;
  FState := pus_Connecting;
  { avformat_network_init() initialises the TLS providers and the socket layer.
    libav calls it implicitly for most protocols, but an RTMPS or HTTPS target
    would fail without it, and it is cheap. }
  if Assigned(avformat_network_init) then
    begin
      r := avformat_network_init();
      if r < 0 then
          DoStatus('Z.FFMPEG.Pusher: avformat_network_init: %s', [av_err2str(r)]);
    end;

  if FVideo_Ctx = nil then
    begin
      if not Open_Video_Encoder then
        begin
          FState := pus_Failed;
          exit;
        end;
      if FAudio_Enabled then
        if not Open_Audio_Encoder then
          begin
            Close_Encoders;
            FState := pus_Failed;
            exit;
          end;
    end;

  if not Open_Container then
    begin
      Inc(FStats.Connect_Failed);
      FState := pus_Reconnecting;
      FCur_Delay_MS := FReconnect_Delay_MS;
      FNext_Attempt_Tick := GetTimeTick + Cardinal(FCur_Delay_MS);
      exit;
    end;

  { A fresh session starts its own time line only when nothing was published
    before; after a reconnect the counter continues so the server sees one
    continuous stream. }
  if FNext_Video_PTS = 0 then
    begin
      FStart_US := av_gettime_relative();
      FAudio_PTS := 0;
    end;
  Result := True;
end;

function TFFMPEG_Pusher.Open: Boolean;
begin
  Critical.Acquire;
  try
      Result := Internal_Open;
      Notify;
  finally
      Critical.Release;
  end;
end;

procedure TFFMPEG_Pusher.Close;
begin
  Critical.Acquire;
  try
      { No abort flag here: the trailer is written with a full IO timeout, and a
        cancelled socket would only lose the tail of the stream. }
      FClosing := True;
      try
          if FState = pus_Streaming then
              Close_Container(True)
          else
              Close_Container(False);
      finally
          FClosing := False;
      end;
      Close_Encoders;
      Drop_PCM;
      if FState <> pus_Failed then
          FState := pus_Closed;
      { Freeze the session duration before the clock is reset.  The Stats getter
        derives Live_Seconds from FStart_US, so clearing it first reported a
        session that had lasted zero seconds - which is exactly what a caller
        reading Stats after Close (or the status line below) would print. }
      if FStart_US > 0 then
          FStats.Live_Seconds := (av_gettime_relative() - FStart_US) / 1000000;
      FStart_US := 0;
      FNext_Video_PTS := 0;
      FAudio_PTS := 0;
      FAbort := False;
      DoStatus('Z.FFMPEG.Pusher: closed (%s)', [FFMPEG_Pusher_Stats_Text(FStats)]);
      Notify;
  finally
      Critical.Release;
  end;
end;

{ ------------------------------------------------------------ error handling }

procedure TFFMPEG_Pusher.Log_Error(const Where_: string; const Code: Integer);
var
  s: string;
begin
  s := Where_ + ': ' + av_err2str(Code);
  FStats.Last_Error := s;
  FStats.Last_Error_Code := Code;
  DoStatus('Z.FFMPEG.Pusher: %s', [s]);
end;

procedure TFFMPEG_Pusher.Break_Connection(const Reason_: string; const Code: Integer);
begin
  Inc(FStats.Write_Errors);
  FStats.Last_Error := Format('%s (%s)', [Reason_, av_err2str(Code)]);
  FStats.Last_Error_Code := Code;
  DoStatus('Z.FFMPEG.Pusher: link lost: %s', [FStats.Last_Error]);

  { No trailer: the peer is gone, and writing one would block again. }
  Close_Container(False);
  FBroken_Tick := GetTimeTick;
  FState := pus_Reconnecting;
  if FBroken_Tick = 0 then
      FBroken_Tick := 1;
  FCur_Delay_MS := FReconnect_Delay_MS;
  FNext_Attempt_Tick := GetTimeTick + Cardinal(FCur_Delay_MS);
  if not FAuto_Reconnect then
      FState := pus_Failed;
  Notify;
end;

function TFFMPEG_Pusher.Allow_Reconnect_Now: Boolean;
begin
  Result := False;
  if not FAuto_Reconnect then
    begin
      FState := pus_Failed;
      exit;
    end;
  { Give up only when the caller asked for it: a camera retries for ever. }
  if (FReconnect_Give_Up_MS > 0) and (FBroken_Tick <> 0) then
    if Int64(GetTimeTick) - Int64(FBroken_Tick) > FReconnect_Give_Up_MS then
      begin
        FState := pus_Failed;
        exit;
      end;
  if Int64(GetTimeTick) - Int64(FNext_Attempt_Tick) < 0 then
      exit; // still in backoff
  Result := True;
end;

function TFFMPEG_Pusher.Try_Reconnect: Boolean;
var
  now_us: Int64;
  Gap_MS: Int64;
begin
  Result := False;
  FState := pus_Connecting;
  DoStatus('Z.FFMPEG.Pusher: reconnecting to %s', [FURL.Text]);
  if not Open_Container then
    begin
      Inc(FStats.Connect_Failed);
      FCur_Delay_MS := FCur_Delay_MS * 2;
      if FCur_Delay_MS > FReconnect_Max_Delay_MS then
          FCur_Delay_MS := FReconnect_Max_Delay_MS;
      FNext_Attempt_Tick := GetTimeTick + Cardinal(FCur_Delay_MS);
      FState := pus_Reconnecting;
      DoStatus('Z.FFMPEG.Pusher: reconnect failed, next attempt in %d ms', [FCur_Delay_MS]);
      Notify;
      exit;
    end;
  Inc(FStats.Reconnect_Count);
  { Rebase the timeline before the next picture is timed.  The wall clock kept
    running while the link was down, and Push_Raster derives the PTS from
    (now - FStart_US); without this the first picture after an eight second
    outage would carry a PTS eight seconds ahead of the last one sent, which
    every player and every HLS segmenter reads as a discontinuity or a freeze.
    Moving FStart_US by exactly the downtime makes the next picture land on
    FNext_Video_PTS, so the stream continues where it stopped. }
  if (FStart_US > 0) and (FNext_Video_PTS > 0) then
    begin
      now_us := av_gettime_relative();
      Gap_MS := (now_us - FStart_US) * 1000 div 1000000 - FNext_Video_PTS * 1000 div FFPS;
      FStart_US := now_us - Int64(FNext_Video_PTS) * 1000000 div FFPS;
      if Gap_MS < 0 then
          Gap_MS := 0;
      DoStatus('Z.FFMPEG.Pusher: timeline rebased, %d ms of outage removed from the PTS', [Gap_MS]);
    end;
  { One second of pictures already went by while the link was down; make the
    next picture an IDR so the new session starts cleanly. }
  FForce_IDR := True;
  DoStatus('Z.FFMPEG.Pusher: reconnected (#%d)', [FStats.Reconnect_Count]);
  Notify;
  Result := True;
end;

{ -------------------------------------------------------------------- video }

function TFFMPEG_Pusher.Ensure_Scaler(const SrcWidth, SrcHeight: Integer): Boolean;
begin
  Result := False;
  if (FVideo_Ctx = nil) or (FVideo_Frame = nil) then
      exit;
  { sws_getCachedContext returns the same context when nothing changed and a
    rebuilt one otherwise; either way the assignment must be kept. The caller
    may change the raster size between frames (a preview window that was
    resized), so this runs per frame and costs nothing when the size matches. }
  FSWS := sws_getCachedContext(FSWS,
    SrcWidth, SrcHeight, Input_Pixel_Format,
    FVideo_Frame^.width, FVideo_Frame^.height, TAVPixelFormat(FVideo_Frame^.format),
    Integer(SWS_BILINEAR), nil, nil, nil);
  Result := FSWS <> nil;
  if not Result then
      DoStatus('Z.FFMPEG.Pusher: sws_getCachedContext failed (%dx%d %s -> %dx%d fmt %d)',
      [SrcWidth, SrcHeight, Input_Pixel_Format_Name, FVideo_Frame^.width,
      FVideo_Frame^.height, FVideo_Frame^.format]);
end;

function TFFMPEG_Pusher.Encode_Video(raster: TMRaster; const PTS: Int64): Boolean;
var
  r, lines: Integer;
begin
  Result := False;
  if not Ensure_Scaler(raster.Width, raster.Height) then
      exit;

  { The encoder may still read the previous contents of the frame: ask libav
    for a private buffer *before* writing into it. }
  r := av_frame_make_writable(FVideo_Frame);
  if r < 0 then
    begin
      Log_Error('av_frame_make_writable(video)', r);
      exit;
    end;

  FRGB_Frame^.data[0] := PByte(raster.Bits);
  FRGB_Frame^.linesize[0] := raster.Width * SizeOf(TRColor);
  FRGB_Frame^.width := raster.Width;
  FRGB_Frame^.height := raster.Height;

  lines := sws_scale(FSWS, av_frame_data_ptr(FRGB_Frame), av_frame_line_ptr(FRGB_Frame),
    0, raster.Height, av_frame_data_ptr(FVideo_Frame), av_frame_line_ptr(FVideo_Frame));
  if lines <> FVideo_Frame^.height then
    begin
      DoStatus('Z.FFMPEG.Pusher: sws_scale produced %d of %d lines', [lines, FVideo_Frame^.height]);
      exit;
    end;

  FVideo_Frame^.pts := PTS;
  if FForce_IDR then
    begin
      { x264 / x265 turn a forced I picture into an IDR, which is what a viewer
        that just joined needs. }
      FVideo_Frame^.pict_type := AV_PICTURE_TYPE_I;
      FVideo_Frame^.flags := FVideo_Frame^.flags or AV_FRAME_FLAG_KEY;
      FForce_IDR := False;
      DoStatus('Z.FFMPEG.Pusher: forcing IDR at pts %d', [PTS]);
    end
  else
      FVideo_Frame^.pict_type := AV_PICTURE_TYPE_NONE;

  r := avcodec_send_frame(FVideo_Ctx, FVideo_Frame);
  if r < 0 then
    begin
      Log_Error('avcodec_send_frame(video)', r);
      exit;
    end;

  Drain_Video_Packets;
  Result := True;
end;

procedure TFFMPEG_Pusher.Drain_Video_Packets;
var
  r: Integer;
begin
  if (FVideo_Ctx = nil) or (FPkt = nil) then
      exit;
  while True do
    begin
      r := avcodec_receive_packet(FVideo_Ctx, FPkt);
      if (r = AVERROR_EAGAIN) or (r = AVERROR_EOF) then
          Break;
      if r < 0 then
        begin
          Log_Error('avcodec_receive_packet(video)', r);
          Break;
        end;
      if (FVideo_Stream = nil) then
        begin
          av_packet_unref(FPkt);
          Break;
        end;
      FPkt^.stream_index := FVideo_Stream^.index;
      Pusher_Rescale_Packet(FPkt, FVideo_Ctx^.time_base, FVideo_Stream^.time_base);
      if (FPkt^.flags and AV_PKT_FLAG_KEY) <> 0 then
          Inc(FStats.Key_Frames);
      if not Write_Packet(FPkt) then
        begin
          av_packet_unref(FPkt);
          Break;
        end;
      av_packet_unref(FPkt);
    end;
end;

procedure TFFMPEG_Pusher.Drain_Audio_Packets;
var
  r: Integer;
begin
  if (FAudio_Ctx = nil) or (FPkt = nil) then
      exit;
  while True do
    begin
      r := avcodec_receive_packet(FAudio_Ctx, FPkt);
      if (r = AVERROR_EAGAIN) or (r = AVERROR_EOF) then
          Break;
      if r < 0 then
        begin
          Log_Error('avcodec_receive_packet(audio)', r);
          Break;
        end;
      if FAudio_Stream = nil then
        begin
          av_packet_unref(FPkt);
          Break;
        end;
      FPkt^.stream_index := FAudio_Stream^.index;
      Pusher_Rescale_Packet(FPkt, FAudio_Ctx^.time_base, FAudio_Stream^.time_base);
      if not Write_Packet(FPkt) then
        begin
          av_packet_unref(FPkt);
          Break;
        end;
      av_packet_unref(FPkt);
    end;
end;

function TFFMPEG_Pusher.Write_Packet(pkt: PAVPacket): Boolean;
var
  r, size_, idx: Integer;
begin
  Result := False;
  if (FFmt = nil) or (not FHeader_Written) or (pkt = nil) then
      exit;
  { av_interleaved_write_frame takes ownership of the packet and blanks it, so
    the stream index and the payload size have to be read before the call -
    afterwards every packet looks like stream 0 with a zero size. }
  size_ := pkt^.size;
  idx := pkt^.stream_index;
  { Every write refreshes the deadline: a server that stalls for longer than
    IO_Timeout_MS is treated as gone. }
  FIOD_Deadline := av_gettime_relative() + Int64(FIO_Timeout_MS) * 1000;
  r := av_interleaved_write_frame(FFmt, pkt);
  if r < 0 then
    begin
      { During an orderly shutdown the peer may already be gone; that is not a
        link failure and must not start a reconnect. }
      if FClosing then
        begin
          FStats.Last_Error := Format('trailer write failed: %s', [av_err2str(r)]);
          DoStatus('Z.FFMPEG.Pusher: %s', [FStats.Last_Error]);
          exit;
        end;
      Break_Connection(Format('av_interleaved_write_frame(stream %d)', [idx]), r);
      exit;
    end;
  Inc(FStats.Packet_Bytes, size_);
  Inc(FStats.Bytes_Sent, size_);
  Inc(FBytes_Window, size_);
  if (FVideo_Stream <> nil) and (idx = FVideo_Stream^.index) then
      Inc(FStats.Video_Packets)
  else
      Inc(FStats.Audio_Packets);
  Result := True;
end;

{ -------------------------------------------------------------------- audio }

procedure TFFMPEG_Pusher.Append_PCM(p: Pointer; const Samples: Integer);
var
  bytes: Integer;
begin
  if (p = nil) or (Samples <= 0) then
      exit;
  bytes := Samples * FAudio_Channels * SizeOf(SmallInt);
  if bytes <= 0 then
      exit;
  { Bounded backlog: a producer that runs ahead of the link must not turn into
    seconds of latency. The oldest bytes go, which is the same choice a hardware
    encoder makes. }
  if FAudio_Buf_Len + bytes > C_Pusher_Audio_Backlog_Max then
    begin
      DoStatus('Z.FFMPEG.Pusher: PCM backlog over %d bytes, dropping the oldest sound',
        [C_Pusher_Audio_Backlog_Max]);
      Drop_PCM;
    end;
  if FAudio_Buf_Len + bytes > FAudio_Buf_Cap then
    begin
      if FAudio_Buf_Cap = 0 then
          FAudio_Buf_Cap := 64 * 1024;
      while FAudio_Buf_Len + bytes > FAudio_Buf_Cap do
          FAudio_Buf_Cap := FAudio_Buf_Cap * 2;
      if FAudio_Buf = nil then
          FAudio_Buf := GetMemory(FAudio_Buf_Cap)
      else
          FAudio_Buf := ReAllocMemory(FAudio_Buf, FAudio_Buf_Cap);
    end;
  Move(p^, PByte(NativeUInt(FAudio_Buf) + NativeUInt(FAudio_Buf_Len))^, bytes);
  Inc(FAudio_Buf_Len, bytes);
end;

procedure TFFMPEG_Pusher.Drop_PCM;
begin
  FAudio_Buf_Len := 0;
  if FAudio_Frame <> nil then
      FAudio_Frame^.pts := AV_NOPTS_VALUE;
end;

procedure TFFMPEG_Pusher.Sync_Audio_Clock;
var
  expected: Int64;
begin
  if FStart_US = 0 then
      exit;
  expected := Int64(av_gettime_relative() - FStart_US) * FAudio_Rate div 1000000;
  { Half a second is the tolerance: below that the sound is still usable against
    the picture, above it a viewer hears the offset. }
  if Abs(expected - FAudio_PTS) > (FAudio_Rate div 2) then
    begin
      { Rate limited: a producer that simply cannot deliver real time audio
        would otherwise fill the log with one line per frame. }
      if Int64(av_gettime_relative()) - FLast_Audio_Resync_US > 5000000 then
        begin
          DoStatus('Z.FFMPEG.Pusher: audio clock resync %d -> %d samples', [FAudio_PTS, expected]);
          FLast_Audio_Resync_US := av_gettime_relative();
        end;
      FAudio_PTS := expected;
      { The bytes that were waiting describe the time before the outage; keeping
        them would add latency for as long as the outage lasted. }
      FAudio_Buf_Len := 0;
    end;
end;

function TFFMPEG_Pusher.Fill_Audio_Frame: Boolean;
var
  need, r: Integer;
  src: Pointer;
begin
  Result := False;
  if (FAudio_Frame = nil) or (FSWR = nil) then
      exit;
  need := FAudio_Frame_Size * FAudio_Channels * SizeOf(SmallInt);
  if FAudio_Buf_Len < need then
      exit;

  r := av_frame_make_writable(FAudio_Frame);
  if r < 0 then
    begin
      Log_Error('av_frame_make_writable(audio)', r);
      exit;
    end;

  src := FAudio_Buf;
  { swr_convert wants plane pointers: frame.data is exactly that array. }
  r := swr_convert(FSWR, PPByte(@FAudio_Frame^.data[0]), FAudio_Frame_Size,
    PPByte(@src), FAudio_Frame_Size);
  if r < 0 then
    begin
      Log_Error('swr_convert', r);
      exit;
    end;
  if r <> FAudio_Frame_Size then
    begin
      { A short conversion means the resampler is still buffering, which must
        not happen with equal in/out rates. Report it rather than publishing a
        frame with stale samples in its tail. }
      DoStatus('Z.FFMPEG.Pusher: swr_convert returned %d of %d samples', [r, FAudio_Frame_Size]);
      exit;
    end;

  FAudio_Frame^.pts := FAudio_PTS;
  Inc(FAudio_PTS, FAudio_Frame_Size);

  { Drop the consumed bytes. }
  Dec(FAudio_Buf_Len, need);
  if FAudio_Buf_Len > 0 then
      Move(PByte(NativeUInt(FAudio_Buf) + NativeUInt(need))^, FAudio_Buf^, FAudio_Buf_Len);

  r := avcodec_send_frame(FAudio_Ctx, FAudio_Frame);
  if r < 0 then
    begin
      Log_Error('avcodec_send_frame(audio)', r);
      exit;
    end;
  Result := True;
end;

function TFFMPEG_Pusher.Encode_Audio_From_PCM: Boolean;
var
  guard: Integer;
begin
  Result := False;
  guard := 0;
  while FAudio_Buf_Len >= (FAudio_Frame_Size * FAudio_Channels * SizeOf(SmallInt)) do
    begin
      Inc(guard);
      if guard > 256 then
        begin
          DoStatus('Z.FFMPEG.Pusher: audio backlog loop guard hit, dropping %d bytes', [FAudio_Buf_Len]);
          FAudio_Buf_Len := 0;
          Break;
        end;
      Sync_Audio_Clock;
      if not Fill_Audio_Frame then
          Break;
      Drain_Audio_Packets;
      Result := True;
      Inc(FStats.Audio_Samples, FAudio_Frame_Size);
    end;
end;

function TFFMPEG_Pusher.Push_Audio_PCM(p: Pointer; const Samples: Integer): Boolean;
begin
  Result := False;
  if (not FAudio_Enabled) or (p = nil) or (Samples <= 0) then
      exit;
  Critical.Acquire;
  try
      if not FConnected then
        begin
          Inc(FStats.Audio_Dropped, Samples);
          exit;
        end;
      Append_PCM(p, Samples);
      Result := Encode_Audio_From_PCM;
  finally
      Critical.Release;
  end;
end;

function TFFMPEG_Pusher.Push_Audio_Silence(const Samples: Integer): Boolean;
var
  buf: Pointer;
  bytes: Integer;
begin
  Result := False;
  if (not FAudio_Enabled) or (Samples <= 0) then
      exit;
  bytes := Samples * FAudio_Channels * SizeOf(SmallInt);
  buf := GetMemory(bytes);
  try
      FillChar(buf^, bytes, 0);
      Result := Push_Audio_PCM(buf, Samples);
  finally
      FreeMemory(buf);
  end;
end;

{ --------------------------------------------------------------------- push }

function TFFMPEG_Pusher.Push_Raster(raster: TMRaster): Boolean;
var
  now_us, expected: Int64;
begin
  Result := False;
  if raster = nil then
      exit;
  Critical.Acquire;
  try
      Inc(FStats.Frames_Pushed);

      if not FConnected then
        begin
          if not Allow_Reconnect_Now then
            begin
              Inc(FStats.Frames_Dropped);
              exit;
            end;
          if not Try_Reconnect then
            begin
              Inc(FStats.Frames_Dropped);
              exit;
            end;
        end;

      now_us := av_gettime_relative();
      if FStart_US = 0 then
          FStart_US := now_us;
      { The slot this picture belongs to, in 1/fps units, rounded to the nearest
        slot: a producer that jitters by a few milliseconds around the nominal
        period must keep every frame, while a producer that really is faster
        than FPS still collides with a slot that is already used and gets
        dropped. Truncation would have dropped half of a perfect 25 fps feed. }
      expected := ((now_us - FStart_US) * FFPS + 500000) div 1000000;
      if expected < FNext_Video_PTS then
        begin
          { The slot was already handed out. Two cases hide behind that:
             - the previous picture landed late in its own slot and its rounded
               slot is this one (one slot of overlap). Dropping here makes the
               muxer lose a frame every time the producer has one slow frame,
               which is what a camera does all day. One slot of catch-up is
               accepted instead, which keeps the PTS counter at exactly FPS
               and cannot run away: the next picture is measured against the
               wall clock again and lands where it belongs.
             - the producer is genuinely too fast (two or more slots of
               overlap). Then the picture is a duplicate of the same instant
               and is dropped; keeping it would make the stream play fast. }
          if (FNext_Video_PTS - expected) > 1 then
            begin
              Inc(FStats.Frames_Dropped);
              exit;
            end;
          expected := FNext_Video_PTS;
        end;

      if not Encode_Video(raster, expected) then
        begin
          Inc(FStats.Frames_Dropped);
          exit;
        end;

      FNext_Video_PTS := expected + 1;
      Inc(FStats.Frames_Encoded);
      Result := True;
  finally
      Critical.Release;
  end;
end;

procedure TFFMPEG_Pusher.Request_Key_Frame;
begin
  Critical.Acquire;
  try
      FForce_IDR := True;
  finally
      Critical.Release;
  end;
end;

initialization

finalization

end.
