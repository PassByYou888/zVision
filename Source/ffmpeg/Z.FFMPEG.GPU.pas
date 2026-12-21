{ * Z.FFMPEG.GPU - one switch, every vendor.                                  * }
{                                                                            }
{   The rest of the binding only echoed whatever encoder name the caller     }
{   passed in ('h264_nvenc', 'h264_cuvid', ...). This unit turns a single     }
{   boolean - "use the GPU" - into a concrete, verified backend:             }
{                                                                            }
{     * it asks libavutil which hardware device types this machine can       }
{       really create (CUDA, D3D11VA, DXVA2, QSV, VAAPI, VideoToolbox,       }
{       MediaCodec, V4L2-M2M, ...), once per process;                        }
{     * it keeps a per-codec, per-platform table of the hardware encoders    }
{       and decoders FFmpeg ships (NVIDIA NVENC, AMD AMF, Intel QSV, VA-API, }
{       D3D12VA, Vulkan, VideoToolbox, MediaCodec, the V4L2-M2M / MMAL /     }
{       RKMPP family used by Raspberry Pi class boards);                     }
{     * it orders that table so a backend whose device was really created    }
{       comes first and one whose device is absent comes last - a vendor     }
{       neutral preference that adapts to the machine without configuration; }
{     * availability of the *name* is never trusted on its own: the caller   }
{       opens a candidate and falls back to the next one when the driver     }
{       says no (a machine can ship h264_nvenc and have no CUDA driver).     }
{                                                                            }
{   Decoding additionally needs a get_format callback: libavcodec asks which }
{   pixel format to decode into, and this unit answers with the device format }
{   registered for that AVCodecContext. Frames then arrive in device memory  }
{   and FFMPEG_GPU_Source_Frame() maps them back to system memory            }
{   (av_hwframe_transfer_data), which is what the raster pipeline needs.     }
{ ============================================================================ }

unit Z.FFMPEG.GPU;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status,
  Z.FFMPEG;

type
  { Which vendor a backend belongs to. Informational: it drives log text and
    lets a test assert "AMD was picked" without reading encoder names. }
  TFFMPEG_GPU_Vendor = (gvUnknown, gvNVIDIA, gvAMD, gvIntel, gvApple, gvARM);

  { One hardware encoder candidate. Device_Type = GPU_No_Device means the
    encoder takes system memory frames and uploads them itself (NVENC, AMF,
    QSV, VideoToolbox, V4L2-M2M); otherwise frames have to be uploaded into
    that device by us (VA-API, D3D12VA, Vulkan). }
  TFFMPEG_GPU_Plan = record
    Name: string;
    Vendor: TFFMPEG_GPU_Vendor;
    Device_Type: Integer;
  end;
  TFFMPEG_GPU_Plans = array of TFFMPEG_GPU_Plan;

  { One hardware decoder candidate. Named_Decoder = '' means "the normal
    decoder for this codec plus a hwaccel device"; a name means the decoder
    itself is the hardware implementation (V4L2-M2M, MMAL, RKMPP) and no
    AVHWDeviceContext is involved. }
  TFFMPEG_GPU_Decode_Plan = record
    Named_Decoder: string;
    Device_Type: Integer;
    Pix_Fmt: TAVPixelFormat;
    Vendor: TFFMPEG_GPU_Vendor;
  end;
  TFFMPEG_GPU_Decode_Plans = array of TFFMPEG_GPU_Decode_Plan;

  TFFMPEG_GPU_Device_Report = record
    Device_Type: Integer;
    Device_Name: string;
    Available: Boolean;
    Error_Text: string;
  end;
  TFFMPEG_GPU_Device_Reports = array of TFFMPEG_GPU_Device_Report;

  { Injection point for the test harness: a fake probe lets the ordering logic
    run on a machine that has no GPU at all. }
  { Plain function pointer, not a method pointer: FPC 3.2.2 in Delphi mode
    refuses to call a method pointer from a plain function ("wrong number of
    parameters"), and the policy code is deliberately not a class. }
  TFFMPEG_GPU_Device_Probe = function(ADevice_Type: Integer): Boolean;

  { The result of opening one decoder on hardware: everything the caller needs
    to decode, download frames and release the stream again. Codec may differ
    from the one that was asked for, because the IoT backends (V4L2-M2M /
    MMAL / RKMPP) are separate named decoders. }
  TFFMPEG_GPU_Decoder_Handle = record
    Codec: PAVCodec;
    Context: PAVCodecContext;
    Device_Ref: PAVBufferRef;
    Device_Type: Integer;
    Pix_Fmt: TAVPixelFormat;
    Active: Boolean;
    Backend: string;
  end;

const
  { Sentinel for "this encoder / decoder needs no AVHWDeviceContext". }
  GPU_No_Device = -1;

function FFMPEG_GPU_Vendor_Name(const AVendor: TFFMPEG_GPU_Vendor): string;
/// C name of an AVHWDeviceType, with a table that does not depend on the build.
function FFMPEG_GPU_Device_Type_Name(const ADevice_Type: Integer): string;

/// Creates the device once per process and caches the verdict and the error.
function FFMPEG_GPU_Device_Available(const ADevice_Type: Integer;
  out AError_Text: string): Boolean;
/// Drops the cached probe results; call after Load_ffmpeg / Free_ffmpeg.
procedure FFMPEG_GPU_Reset;
/// Every device type the loaded libavutil knows, with its cached verdict.
function FFMPEG_GPU_Device_Reports: TFFMPEG_GPU_Device_Reports;

{ Fault injection, for tests only.

  A test can install a probe hook that claims a device exists on a machine
  where it does not. The whole production path - planner, writer, reader,
  extract tool - then takes it at face value and discovers the truth where a
  real machine would: at avcodec_open2(), at the first frame, at the first
  upload. That is how the fallback is exercised without owning every GPU.
  Assign nil to go back to real probing. }
procedure FFMPEG_GPU_Set_Probe_Hook(const AHook: TFFMPEG_GPU_Device_Probe);
function FFMPEG_GPU_Get_Probe_Hook: TFFMPEG_GPU_Device_Probe;

{ The default value of the GPU switch for every object created from now on.
  Off by default, so existing callers keep the software path unless they ask.
  Tools that have no switch of their own (ExtractVideoAsH264, the extract
  tool behind the players) read it as their starting value. }
function FFMPEG_GPU_Default: Boolean;
procedure FFMPEG_GPU_Set_Default(const AValue: Boolean);

/// Encoder preference list for one codec on one platform.
/// AProbe = nil means "use the real device probe".
function FFMPEG_GPU_Encoder_Plans(const ACodec_ID: TAVCodecID;
  const APlatform: TExecutePlatform;
  AProbe: TFFMPEG_GPU_Device_Probe): TFFMPEG_GPU_Plans;
/// Decoder preference list for one codec; same probe convention.
function FFMPEG_GPU_Decoder_Plans(const ACodec: PAVCodec; const ACodec_ID: TAVCodecID;
  const APlatform: TExecutePlatform;
  AProbe: TFFMPEG_GPU_Device_Probe): TFFMPEG_GPU_Decode_Plans;

function FFMPEG_GPU_Open_Decoder_Any(const ACodec: PAVCodec;
  const APar: PAVCodecParameters; out AHandle: TFFMPEG_GPU_Decoder_Handle): Boolean;

{ Releases a handle built by FFMPEG_GPU_Open_Decoder_Any and resets it. }
procedure FFMPEG_GPU_Close_Decoder_Handle(var AHandle: TFFMPEG_GPU_Decoder_Handle);

/// True when the pixel format lives in device memory (AV_PIX_FMT_FLAG_HWACCEL).
function FFMPEG_GPU_Is_HW_Pix_Fmt(const AFmt: TAVPixelFormat): Boolean;
/// System memory format to upload from / download to for a device format.
function FFMPEG_GPU_Preferred_SW_Fmt(const AHW_Fmt: TAVPixelFormat): TAVPixelFormat;
/// Device type an encoder needs for a hardware pixel format, or GPU_No_Device.
function FFMPEG_GPU_Encoder_Device_For(const ACodec: PAVCodec;
  const AHW_Fmt: TAVPixelFormat): Integer;
/// Device type a decoder supports for hwaccel decoding, plus its pixel format.
function FFMPEG_GPU_Decoder_HW_Pix_Fmt(const ACodec: PAVCodec;
  const ADevice_Type: Integer; out APix_Fmt: TAVPixelFormat): Boolean;

/// av_hwdevice_ctx_create() wrapper. The caller owns ADevice_Ref.
function FFMPEG_GPU_Open_Device(const ADevice_Type: Integer;
  const ADevice_Name: string; out ADevice_Ref: PAVBufferRef;
  out AError_Text: string): Boolean;

{ One decoder context, opened on one hardware device.

  Creates the device, makes the context reference it, installs the get_format
  callback that answers with AHW_Fmt and binds the pair, then opens the codec.
  Any failure releases everything it created and leaves ACtx nil, so the caller
  can simply try the next entry of FFMPEG_GPU_Decoder_Plans(). }
function FFMPEG_GPU_Open_Decoder(const ACodec: PAVCodec;
  const APar: PAVCodecParameters; const ADevice_Type: Integer;
  const AHW_Fmt: TAVPixelFormat; out ACtx: PAVCodecContext;
  out ADevice_Ref: PAVBufferRef; out AError_Text: string): Boolean;
/// Builds an AVHWFramesContext for AHW_Fmt / SW_Fmt at AWidth x AHeight.
function FFMPEG_GPU_Make_HW_Frames(const ADevice_Ref: PAVBufferRef;
  const AHW_Fmt, ASW_Fmt: TAVPixelFormat; const AWidth, AHeight: Integer;
  out AFrames_Ref: PAVBufferRef; out AError_Text: string): Boolean;

/// get_format bookkeeping: bind one context to the device pixel format it
/// should decode into.
procedure FFMPEG_GPU_Bind_Format(const ACtx: PAVCodecContext;
  const AFmt: TAVPixelFormat);
procedure FFMPEG_GPU_Unbind_Format(const ACtx: PAVCodecContext);
/// The callback itself; assign it to AVCodecContext.get_format.
function FFMPEG_GPU_Get_Format(ACtx: PAVCodecContext;
  AFmts: PAVPixelFormat): TAVPixelFormat; cdecl;

/// Maps a decoded hardware frame to system memory. Returns AFrame itself when
/// it is already a software frame, ASW_Frame when it was downloaded, nil on a
/// transfer error. ASW_Frame is allocated on first use and reused afterwards.
function FFMPEG_GPU_Source_Frame(const AFrame: PAVFrame;
  var ASW_Frame: PAVFrame; const AHW_Pix_Fmt: TAVPixelFormat): PAVFrame;

implementation

type
  TGPU_Device_State = record
    Probed: Boolean;
    Available: Boolean;
    Error_Text: string;
  end;

  TGPU_Seed = record
    Name: string;
    Vendor: TFFMPEG_GPU_Vendor;
    Device_Type: Integer;
    Platforms: Integer;
  end;
  TGPU_Seeds = array of TGPU_Seed;

const
  GPU_Max_Device_Types = 16;

  PF_WIN = 1;
  PF_LINUX = 2;
  PF_MAC = 4;
  PF_ANDROID = 8;
  PF_IOS = 16;
  PF_BSD = 32;
  PF_OTHER = 64;

  { Fallback names, used when av_hwdevice_get_type_name() is not exported.
    Index = AVHWDeviceType, values from Z.FFMPEG.Enum.inc. }
  GPU_Device_Names: array[0..14] of string = (
    'none', 'vdpau', 'cuda', 'vaapi', 'dxva2', 'qsv', 'videotoolbox',
    'd3d11va', 'drm', 'opencl', 'mediacodec', 'vulkan', 'd3d12va', 'amf',
    'ohcodec');

var
  GPU_Device_State: array[0..GPU_Max_Device_Types - 1] of TGPU_Device_State;
  GPU_Device_Lock: TCritical = nil;

  GPUPick_Ctx: array of PAVCodecContext;
  GPUPick_Fmt: array of TAVPixelFormat;
  GPUPick_Lock: TCritical = nil;

  { Test-only fault injection; nil means real probing. }
  GPU_Probe_Hook: TFFMPEG_GPU_Device_Probe = nil;
  { Starting value of the GPU switch for newly created objects. }
  GPU_Default_On: Boolean = False;

procedure FFMPEG_GPU_Set_Probe_Hook(const AHook: TFFMPEG_GPU_Device_Probe);
begin
  GPU_Probe_Hook := AHook;
end;

function FFMPEG_GPU_Get_Probe_Hook: TFFMPEG_GPU_Device_Probe;
begin
  Result := GPU_Probe_Hook;
end;

function FFMPEG_GPU_Default: Boolean;
begin
  Result := GPU_Default_On;
end;

procedure FFMPEG_GPU_Set_Default(const AValue: Boolean);
begin
  GPU_Default_On := AValue;
end;

function GPU_Lock: TCritical;
begin
  if GPU_Device_Lock = nil then
      GPU_Device_Lock := TCritical.Create('Z.FFMPEG.GPU.Device');
  Result := GPU_Device_Lock;
end;

function GPU_Pick_Lock: TCritical;
begin
  if GPUPick_Lock = nil then
      GPUPick_Lock := TCritical.Create('Z.FFMPEG.GPU.Pick');
  Result := GPUPick_Lock;
end;

function FFMPEG_GPU_Vendor_Name(const AVendor: TFFMPEG_GPU_Vendor): string;
begin
  case AVendor of
    gvNVIDIA: Result := 'NVIDIA';
    gvAMD: Result := 'AMD';
    gvIntel: Result := 'Intel';
    gvApple: Result := 'Apple';
    gvARM: Result := 'ARM/IoT';
    else Result := 'generic';
  end;
end;

function FFMPEG_GPU_Device_Type_Name(const ADevice_Type: Integer): string;
var
  p: PAnsiChar;
begin
  if (ADevice_Type >= 0) and (ADevice_Type <= High(GPU_Device_Names)) then
      Result := GPU_Device_Names[ADevice_Type]
  else
      Result := '#' + IntToStr(ADevice_Type);
  if Assigned(av_hwdevice_get_type_name) then
    begin
      p := av_hwdevice_get_type_name(ADevice_Type);
      if p <> nil then
          Result := string(AnsiString(p));
    end;
end;

function FFMPEG_GPU_Device_Available(const ADevice_Type: Integer;
  out AError_Text: string): Boolean;
var
  ref: PAVBufferRef;
  r: Integer;
  errbuf: array[0..255] of AnsiChar;
begin
  AError_Text := '';
  if (ADevice_Type <= 0) or (ADevice_Type >= GPU_Max_Device_Types) then
    begin
      AError_Text := 'not a device type';
      exit(False);
    end;

  GPU_Lock.Lock;
  try
      if not GPU_Device_State[ADevice_Type].Probed then
        begin
          GPU_Device_State[ADevice_Type].Probed := True;
          GPU_Device_State[ADevice_Type].Available := False;
          if Assigned(GPU_Probe_Hook) then
            begin
              { A lying probe is the whole point of the hook: report what the
                test wants and let the real open path discover the truth. }
              GPU_Device_State[ADevice_Type].Available := GPU_Probe_Hook(ADevice_Type);
              if GPU_Device_State[ADevice_Type].Available then
                  GPU_Device_State[ADevice_Type].Error_Text := ''
              else
                  GPU_Device_State[ADevice_Type].Error_Text := 'reported unavailable by the probe hook';
            end
          else if not Assigned(av_hwdevice_ctx_create) then
              GPU_Device_State[ADevice_Type].Error_Text :=
                'av_hwdevice_ctx_create not exported'
          else
            begin
              ref := nil;
              r := av_hwdevice_ctx_create(@ref, ADevice_Type, nil, nil, 0);
              if r < 0 then
                begin
                  FillChar(errbuf, SizeOf(errbuf), 0);
                  if Assigned(av_strerror) then
                      av_strerror(r, @errbuf[0], SizeOf(errbuf));
                  GPU_Device_State[ADevice_Type].Error_Text :=
                    Format('%s (%d)', [string(AnsiString(PAnsiChar(@errbuf[0]))), r]);
                end
              else
                begin
                  GPU_Device_State[ADevice_Type].Available := True;
                  if ref <> nil then
                      av_buffer_unref(@ref);
                end;
            end;
        end;
      AError_Text := GPU_Device_State[ADevice_Type].Error_Text;
      Result := GPU_Device_State[ADevice_Type].Available;
  finally
      GPU_Lock.UnLock;
  end;
end;

procedure FFMPEG_GPU_Reset;
var
  i: Integer;
begin
  GPU_Lock.Lock;
  try
      for i := 0 to GPU_Max_Device_Types - 1 do
        begin
          GPU_Device_State[i].Probed := False;
          GPU_Device_State[i].Available := False;
          GPU_Device_State[i].Error_Text := '';
        end;
  finally
      GPU_Lock.UnLock;
  end;
end;

function FFMPEG_GPU_Device_Reports: TFFMPEG_GPU_Device_Reports;
var
  t, i, n: Integer;
  p: PAnsiChar;
  err: string;
begin
  SetLength(Result, 0);
  n := 0;
  if Assigned(av_hwdevice_iterate_types) then
    begin
      t := av_hwdevice_iterate_types(Ord(AV_HWDEVICE_TYPE_NONE));
      while t <> Ord(AV_HWDEVICE_TYPE_NONE) do
        begin
          SetLength(Result, n + 1);
          Result[n].Device_Type := t;
          p := nil;
          if Assigned(av_hwdevice_get_type_name) then
              p := av_hwdevice_get_type_name(t);
          if p <> nil then
              Result[n].Device_Name := string(AnsiString(p))
          else
              Result[n].Device_Name := FFMPEG_GPU_Device_Type_Name(t);
          Result[n].Available := False;
          Result[n].Error_Text := '';
          inc(n);
          t := av_hwdevice_iterate_types(t);
        end;
    end;
  { Probing is the expensive part; do it once and let the cache serve later
    callers. }
  for i := 0 to High(Result) do
    begin
      Result[i].Available := FFMPEG_GPU_Device_Available(Result[i].Device_Type, err);
      Result[i].Error_Text := err;
    end;
end;

{ A whole decoder context on one device, for callers that own their own
  context (the extract tool behind the players). }
function FFMPEG_GPU_Open_Decoder(const ACodec: PAVCodec;
  const APar: PAVCodecParameters; const ADevice_Type: Integer;
  const AHW_Fmt: TAVPixelFormat; out ACtx: PAVCodecContext;
  out ADevice_Ref: PAVBufferRef; out AError_Text: string): Boolean;
var
  r: Integer;
begin
  ACtx := nil;
  ADevice_Ref := nil;
  AError_Text := '';
  Result := False;
  if (ACodec = nil) or not Assigned(av_hwdevice_ctx_create) then
    begin
      AError_Text := 'no decoder or no hwcontext support';
      exit;
    end;
  if not FFMPEG_GPU_Open_Device(ADevice_Type, '', ADevice_Ref, AError_Text) then
      exit;
  ACtx := avcodec_alloc_context3(ACodec);
  if ACtx = nil then
    begin
      AError_Text := 'avcodec_alloc_context3 failed';
      av_buffer_unref(@ADevice_Ref);
      exit;
    end;
  if (APar <> nil) and (avcodec_parameters_to_context(ACtx, APar) < 0) then
    begin
      AError_Text := 'avcodec_parameters_to_context failed';
      avcodec_free_context(@ACtx);
      av_buffer_unref(@ADevice_Ref);
      exit;
    end;
  ACtx^.hw_device_ctx := av_buffer_ref(ADevice_Ref);
  ACtx^.get_format := @FFMPEG_GPU_Get_Format;
  FFMPEG_GPU_Bind_Format(ACtx, AHW_Fmt);
  r := avcodec_open2(ACtx, ACodec, nil);
  if r < 0 then
    begin
      AError_Text := Format('avcodec_open2(%s) on %s failed: %d',
        [string(AnsiString(ACodec^.name)), FFMPEG_GPU_Device_Type_Name(ADevice_Type), r]);
      FFMPEG_GPU_Unbind_Format(ACtx);
      avcodec_free_context(@ACtx);
      av_buffer_unref(@ADevice_Ref);
      exit;
    end;
  Result := True;
end;

function FFMPEG_GPU_Open_Decoder_Any(const ACodec: PAVCodec;
  const APar: PAVCodecParameters; out AHandle: TFFMPEG_GPU_Decoder_Handle): Boolean;
var
  plans: TFFMPEG_GPU_Decode_Plans;
  i, r: Integer;
  dec: PAVCodec;
  ctx: PAVCodecContext;
  dev: PAVBufferRef;
  err: string;
begin
  AHandle.Codec := nil;
  AHandle.Context := nil;
  AHandle.Device_Ref := nil;
  AHandle.Device_Type := GPU_No_Device;
  AHandle.Pix_Fmt := AV_PIX_FMT_NONE;
  AHandle.Active := False;
  AHandle.Backend := 'software';
  Result := False;
  if ACodec = nil then
      exit;

  plans := FFMPEG_GPU_Decoder_Plans(ACodec, ACodec^.id, CurrentPlatform, nil);
  for i := 0 to High(plans) do
    begin
      if plans[i].Named_Decoder <> '' then
        begin
          dec := avcodec_find_decoder_by_name(PAnsiChar(AnsiString(plans[i].Named_Decoder)));
          if dec = nil then
              continue;
          ctx := avcodec_alloc_context3(dec);
          if ctx = nil then
              continue;
          if (APar <> nil) and (avcodec_parameters_to_context(ctx, APar) < 0) then
            begin
              avcodec_free_context(@ctx);
              continue;
            end;
          r := avcodec_open2(ctx, dec, nil);
          if r < 0 then
            begin
              avcodec_free_context(@ctx);
              continue;
            end;
          AHandle.Codec := dec;
          AHandle.Context := ctx;
          AHandle.Device_Type := GPU_No_Device;
          AHandle.Pix_Fmt := AV_PIX_FMT_NONE;
          AHandle.Backend := plans[i].Named_Decoder;
          AHandle.Active := True;
          exit(True);
        end
      else if FFMPEG_GPU_Open_Decoder(ACodec, APar, plans[i].Device_Type,
        plans[i].Pix_Fmt, ctx, dev, err) then
        begin
          AHandle.Codec := ACodec;
          AHandle.Context := ctx;
          AHandle.Device_Ref := dev;
          AHandle.Device_Type := plans[i].Device_Type;
          AHandle.Pix_Fmt := plans[i].Pix_Fmt;
          AHandle.Backend := FFMPEG_GPU_Device_Type_Name(plans[i].Device_Type);
          AHandle.Active := True;
          exit(True);
        end;
    end;
end;

procedure FFMPEG_GPU_Close_Decoder_Handle(var AHandle: TFFMPEG_GPU_Decoder_Handle);
begin
  if AHandle.Context <> nil then
      avcodec_free_context(@AHandle.Context);
  if AHandle.Device_Ref <> nil then
      av_buffer_unref(@AHandle.Device_Ref);
  AHandle.Codec := nil;
  AHandle.Context := nil;
  AHandle.Device_Type := GPU_No_Device;
  AHandle.Pix_Fmt := AV_PIX_FMT_NONE;
  AHandle.Active := False;
  AHandle.Backend := 'software';
end;

function FFMPEG_GPU_Is_HW_Pix_Fmt(const AFmt: TAVPixelFormat): Boolean;
var
  desc: PAVPixFmtDescriptor;
begin
  Result := False;
  if (AFmt = AV_PIX_FMT_NONE) or not Assigned(av_pix_fmt_desc_get) then
      exit;
  desc := av_pix_fmt_desc_get(AFmt);
  if desc = nil then
      exit;
  Result := (desc^.flags and AV_PIX_FMT_FLAG_HWACCEL) <> 0;
end;

function FFMPEG_GPU_Preferred_SW_Fmt(const AHW_Fmt: TAVPixelFormat): TAVPixelFormat;
begin
  { NV12 is the one system memory layout every upload path accepts for 8 bit
    4:2:0. 10 bit surfaces are not selected by this binding yet, so the
    generic planar fallback is only a safety net. }
  case AHW_Fmt of
    AV_PIX_FMT_VAAPI, AV_PIX_FMT_CUDA, AV_PIX_FMT_QSV, AV_PIX_FMT_D3D11,
    AV_PIX_FMT_DXVA2_VLD, AV_PIX_FMT_D3D11VA_VLD, AV_PIX_FMT_VULKAN,
    AV_PIX_FMT_VIDEOTOOLBOX, AV_PIX_FMT_MEDIACODEC, AV_PIX_FMT_MMAL,
    AV_PIX_FMT_DRM_PRIME:
      Result := AV_PIX_FMT_NV12;
    else
      Result := AV_PIX_FMT_YUV420P;
  end;
end;

function FFMPEG_GPU_Encoder_Device_For(const ACodec: PAVCodec;
  const AHW_Fmt: TAVPixelFormat): Integer;
var
  cfg: PAVCodecHWConfig;
  i: Integer;
begin
  Result := GPU_No_Device;
  if (ACodec = nil) or not Assigned(avcodec_get_hw_config) then
      exit;
  i := 0;
  while True do
    begin
      cfg := avcodec_get_hw_config(ACodec, i);
      if cfg = nil then
          break;
      if ((cfg^.pix_fmt = AHW_Fmt) or (cfg^.pix_fmt = AV_PIX_FMT_NONE)) and
        ((cfg^.methods and AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX) <> 0) then
        begin
          Result := cfg^.device_type;
          exit;
        end;
      inc(i);
    end;
end;

function FFMPEG_GPU_Decoder_HW_Pix_Fmt(const ACodec: PAVCodec;
  const ADevice_Type: Integer; out APix_Fmt: TAVPixelFormat): Boolean;
var
  cfg: PAVCodecHWConfig;
  i: Integer;
begin
  APix_Fmt := AV_PIX_FMT_NONE;
  Result := False;
  if (ACodec = nil) or not Assigned(avcodec_get_hw_config) then
      exit;
  i := 0;
  while True do
    begin
      cfg := avcodec_get_hw_config(ACodec, i);
      if cfg = nil then
          break;
      if (cfg^.device_type = ADevice_Type) and
        ((cfg^.methods and AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX) <> 0) then
        begin
          APix_Fmt := cfg^.pix_fmt;
          exit(True);
        end;
      inc(i);
    end;
end;

function FFMPEG_GPU_Open_Device(const ADevice_Type: Integer;
  const ADevice_Name: string; out ADevice_Ref: PAVBufferRef;
  out AError_Text: string): Boolean;
var
  r: Integer;
  name_: PAnsiChar;
  errbuf: array[0..255] of AnsiChar;
begin
  ADevice_Ref := nil;
  AError_Text := '';
  Result := False;
  if not Assigned(av_hwdevice_ctx_create) then
    begin
      AError_Text := 'av_hwdevice_ctx_create not exported';
      exit;
    end;
  name_ := nil;
  if ADevice_Name <> '' then
      name_ := PAnsiChar(AnsiString(ADevice_Name));
  r := av_hwdevice_ctx_create(@ADevice_Ref, ADevice_Type, name_, nil, 0);
  if r < 0 then
    begin
      FillChar(errbuf, SizeOf(errbuf), 0);
      if Assigned(av_strerror) then
          av_strerror(r, @errbuf[0], SizeOf(errbuf));
      AError_Text := Format('%s (%d)',
        [string(AnsiString(PAnsiChar(@errbuf[0]))), r]);
      if ADevice_Ref <> nil then
          av_buffer_unref(@ADevice_Ref);
      exit;
    end;
  Result := ADevice_Ref <> nil;
  if not Result then
      AError_Text := 'device reference is nil';
end;

function FFMPEG_GPU_Make_HW_Frames(const ADevice_Ref: PAVBufferRef;
  const AHW_Fmt, ASW_Fmt: TAVPixelFormat; const AWidth, AHeight: Integer;
  out AFrames_Ref: PAVBufferRef; out AError_Text: string): Boolean;
var
  ctx: PAVHWFramesContext;
  r: Integer;
  errbuf: array[0..255] of AnsiChar;
begin
  AFrames_Ref := nil;
  AError_Text := '';
  Result := False;
  if (ADevice_Ref = nil) or not Assigned(av_hwframe_ctx_alloc) then
    begin
      AError_Text := 'no device reference';
      exit;
    end;
  AFrames_Ref := av_hwframe_ctx_alloc(ADevice_Ref);
  if AFrames_Ref = nil then
    begin
      AError_Text := 'av_hwframe_ctx_alloc failed';
      exit;
    end;
  ctx := PAVHWFramesContext(AFrames_Ref^.data);
  ctx^.format := AHW_Fmt;
  ctx^.sw_format := ASW_Fmt;
  ctx^.width := AWidth;
  ctx^.height := AHeight;
  ctx^.initial_pool_size := 0;
  r := av_hwframe_ctx_init(AFrames_Ref);
  if r < 0 then
    begin
      FillChar(errbuf, SizeOf(errbuf), 0);
      if Assigned(av_strerror) then
          av_strerror(r, @errbuf[0], SizeOf(errbuf));
      AError_Text := Format('av_hwframe_ctx_init: %s (%d)',
        [string(AnsiString(PAnsiChar(@errbuf[0]))), r]);
      av_buffer_unref(@AFrames_Ref);
      exit;
    end;
  Result := True;
end;

{ ---------------------------------- plans -------------------------------- }

function Platform_Bits(const APlatform: TExecutePlatform): Integer;
begin
  case APlatform of
    epWin32, epWin64: Result := PF_WIN;
    epLinux32, epLinux64: Result := PF_LINUX;
    epOSX32, epOSX64: Result := PF_MAC;
    epIOS, epIOSSIM: Result := PF_IOS;
    epANDROID32, epANDROID64: Result := PF_ANDROID;
    epBSD: Result := PF_BSD;
    else Result := PF_OTHER;
  end;
end;

function Encoder_Seeds(const ACodec_ID: TAVCodecID): TGPU_Seeds;
  procedure Add(const AName: string; const AVendor: TFFMPEG_GPU_Vendor;
    const ADevice_Type, APlatforms: Integer);
  var
    n: Integer;
  begin
    n := Length(Result);
    SetLength(Result, n + 1);
    Result[n].Name := AName;
    Result[n].Vendor := AVendor;
    Result[n].Device_Type := ADevice_Type;
    Result[n].Platforms := APlatforms;
  end;
begin
  SetLength(Result, 0);
  case ACodec_ID of
    AV_CODEC_ID_H264:
      begin
        Add('h264_nvenc', gvNVIDIA, Ord(AV_HWDEVICE_TYPE_CUDA), PF_WIN or PF_LINUX);
        Add('h264_amf', gvAMD, Ord(AV_HWDEVICE_TYPE_AMF), PF_WIN);
        Add('h264_qsv', gvIntel, Ord(AV_HWDEVICE_TYPE_QSV), PF_WIN or PF_LINUX);
        Add('h264_vaapi', gvUnknown, Ord(AV_HWDEVICE_TYPE_VAAPI), PF_LINUX or PF_BSD);
        Add('h264_d3d12va', gvUnknown, Ord(AV_HWDEVICE_TYPE_D3D12VA), PF_WIN);
        Add('h264_vulkan', gvUnknown, Ord(AV_HWDEVICE_TYPE_VULKAN), PF_WIN or PF_LINUX);
        Add('h264_videotoolbox', gvApple, Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX), PF_MAC or PF_IOS);
        Add('h264_mediacodec', gvARM, GPU_No_Device, PF_ANDROID);
        Add('h264_v4l2m2m', gvARM, GPU_No_Device, PF_LINUX or PF_ANDROID or PF_OTHER);
        Add('h264_rkmpp', gvARM, GPU_No_Device, PF_LINUX or PF_ANDROID or PF_OTHER);
        Add('h264_mmal', gvARM, GPU_No_Device, PF_LINUX or PF_OTHER);
      end;
    AV_CODEC_ID_HEVC:
      begin
        Add('hevc_nvenc', gvNVIDIA, Ord(AV_HWDEVICE_TYPE_CUDA), PF_WIN or PF_LINUX);
        Add('hevc_amf', gvAMD, Ord(AV_HWDEVICE_TYPE_AMF), PF_WIN);
        Add('hevc_qsv', gvIntel, Ord(AV_HWDEVICE_TYPE_QSV), PF_WIN or PF_LINUX);
        Add('hevc_vaapi', gvUnknown, Ord(AV_HWDEVICE_TYPE_VAAPI), PF_LINUX or PF_BSD);
        Add('hevc_d3d12va', gvUnknown, Ord(AV_HWDEVICE_TYPE_D3D12VA), PF_WIN);
        Add('hevc_vulkan', gvUnknown, Ord(AV_HWDEVICE_TYPE_VULKAN), PF_WIN or PF_LINUX);
        Add('hevc_videotoolbox', gvApple, Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX), PF_MAC or PF_IOS);
        Add('hevc_mediacodec', gvARM, GPU_No_Device, PF_ANDROID);
        Add('hevc_v4l2m2m', gvARM, GPU_No_Device, PF_LINUX or PF_ANDROID or PF_OTHER);
        Add('hevc_rkmpp', gvARM, GPU_No_Device, PF_LINUX or PF_ANDROID or PF_OTHER);
      end;
    AV_CODEC_ID_AV1:
      begin
        Add('av1_nvenc', gvNVIDIA, Ord(AV_HWDEVICE_TYPE_CUDA), PF_WIN or PF_LINUX);
        Add('av1_amf', gvAMD, Ord(AV_HWDEVICE_TYPE_AMF), PF_WIN);
        Add('av1_qsv', gvIntel, Ord(AV_HWDEVICE_TYPE_QSV), PF_WIN or PF_LINUX);
        Add('av1_vaapi', gvUnknown, Ord(AV_HWDEVICE_TYPE_VAAPI), PF_LINUX or PF_BSD);
        Add('av1_videotoolbox', gvApple, Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX), PF_MAC or PF_IOS);
        Add('av1_mediacodec', gvARM, GPU_No_Device, PF_ANDROID);
      end;
    AV_CODEC_ID_VP9:
      begin
        Add('vp9_vaapi', gvUnknown, Ord(AV_HWDEVICE_TYPE_VAAPI), PF_LINUX or PF_BSD);
        Add('vp9_qsv', gvIntel, Ord(AV_HWDEVICE_TYPE_QSV), PF_WIN or PF_LINUX);
        Add('vp9_videotoolbox', gvApple, Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX), PF_MAC or PF_IOS);
      end;
  end;
end;

{ Order: 0 = its device really exists, 1 = no device needed, 2 = device
  refused. Stable inside a group so the table order above survives.
  Group 2 entries are dropped instead of being returned last: an encoder or
  decoder built on a device that cannot be created never opens, so trying it
  would only cost time and print driver errors before the same CPU fallback.
  The dropped names are still visible through FFMPEG_GPU_Device_Reports. }
function Order_Plans(const APlans: TFFMPEG_GPU_Plans;
  AProbe: TFFMPEG_GPU_Device_Probe): TFFMPEG_GPU_Plans;
var
  i, j, n, m, g: Integer;
  tmp: TFFMPEG_GPU_Plan;
  group: array of Integer;
  err: string;

  function Group_Of(const ADevice_Type: Integer): Integer;
  begin
    if ADevice_Type = GPU_No_Device then
        exit(1);
    if Assigned(AProbe) then
      begin
        if AProbe(ADevice_Type) then
            exit(0)
        else
            exit(2);
      end;
    if FFMPEG_GPU_Device_Available(ADevice_Type, err) then
        exit(0)
    else
        exit(2);
  end;

begin
  SetLength(Result, 0);
  n := Length(APlans);
  if n = 0 then
      exit;
  SetLength(Result, n);
  for i := 0 to n - 1 do
      Result[i] := APlans[i];
  SetLength(group, n);
  for i := 0 to n - 1 do
      group[i] := Group_Of(Result[i].Device_Type);
  for i := 1 to n - 1 do
    begin
      j := i;
      while (j > 0) and (group[j - 1] > group[j]) do
        begin
          tmp := Result[j];
          Result[j] := Result[j - 1];
          Result[j - 1] := tmp;
          g := group[j];
          group[j] := group[j - 1];
          group[j - 1] := g;
          dec(j);
        end;
    end;
  m := 0;
  for i := 0 to n - 1 do
      if group[i] <> 2 then
        begin
          Result[m] := Result[i];
          inc(m);
        end;
  SetLength(Result, m);
end;

function FFMPEG_GPU_Encoder_Plans(const ACodec_ID: TAVCodecID;
  const APlatform: TExecutePlatform;
  AProbe: TFFMPEG_GPU_Device_Probe): TFFMPEG_GPU_Plans;
var
  seeds: TGPU_Seeds;
  bits, i, n: Integer;
begin
  SetLength(Result, 0);
  bits := Platform_Bits(APlatform);
  seeds := Encoder_Seeds(ACodec_ID);
  n := 0;
  for i := 0 to High(seeds) do
      if (seeds[i].Platforms and bits) <> 0 then
        begin
          SetLength(Result, n + 1);
          Result[n].Name := seeds[i].Name;
          Result[n].Vendor := seeds[i].Vendor;
          Result[n].Device_Type := seeds[i].Device_Type;
          inc(n);
        end;
  Result := Order_Plans(Result, AProbe);
end;

function FFMPEG_GPU_Decoder_Plans(const ACodec: PAVCodec;
  const ACodec_ID: TAVCodecID; const APlatform: TExecutePlatform;
  AProbe: TFFMPEG_GPU_Device_Probe): TFFMPEG_GPU_Decode_Plans;
var
  bits, i, n, n_ok, n_named, n_no: Integer;
  devs: array of Integer;
  ok, named, no_: TFFMPEG_GPU_Decode_Plans;
  plan: TFFMPEG_GPU_Decode_Plan;
  fmt: TAVPixelFormat;
  err: string;
  dec: PAVCodec;

  function Vendor_Of(const ADevice_Type: Integer): TFFMPEG_GPU_Vendor;
  begin
    case ADevice_Type of
      Ord(AV_HWDEVICE_TYPE_CUDA): Result := gvNVIDIA;
      Ord(AV_HWDEVICE_TYPE_AMF): Result := gvAMD;
      Ord(AV_HWDEVICE_TYPE_QSV): Result := gvIntel;
      Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX): Result := gvApple;
      Ord(AV_HWDEVICE_TYPE_MEDIACODEC): Result := gvARM;
      else Result := gvUnknown;
    end;
  end;

  function Is_Available(const ADevice_Type: Integer): Boolean;
  begin
    if Assigned(AProbe) then
        Result := AProbe(ADevice_Type)
    else
        Result := FFMPEG_GPU_Device_Available(ADevice_Type, err);
  end;

  procedure Push_Named(const AName: string);
  begin
    if not Assigned(avcodec_find_decoder_by_name) then
        exit;
    dec := avcodec_find_decoder_by_name(PAnsiChar(AnsiString(AName)));
    if dec = nil then
        exit;
    plan.Named_Decoder := AName;
    plan.Device_Type := GPU_No_Device;
    plan.Pix_Fmt := AV_PIX_FMT_NONE;
    plan.Vendor := gvARM;
    SetLength(named, n_named + 1);
    named[n_named] := plan;
    inc(n_named);
  end;

begin
  SetLength(Result, 0);
  SetLength(ok, 0);
  SetLength(named, 0);
  SetLength(no_, 0);
  n_ok := 0;
  n_named := 0;
  n_no := 0;
  n := 0;
  bits := Platform_Bits(APlatform);

  { Device types worth trying, best first. Every one of them is filtered by
    avcodec_get_hw_config(), so a decoder that cannot use it is skipped
    instead of being attempted and failing later. }
  SetLength(devs, 0);
  if (bits and PF_WIN) <> 0 then
    begin
      SetLength(devs, 6);
      devs[0] := Ord(AV_HWDEVICE_TYPE_D3D11VA);
      devs[1] := Ord(AV_HWDEVICE_TYPE_DXVA2);
      devs[2] := Ord(AV_HWDEVICE_TYPE_CUDA);
      devs[3] := Ord(AV_HWDEVICE_TYPE_QSV);
      devs[4] := Ord(AV_HWDEVICE_TYPE_D3D12VA);
      devs[5] := Ord(AV_HWDEVICE_TYPE_VULKAN);
    end
  else if (bits and PF_LINUX) <> 0 then
    begin
      SetLength(devs, 4);
      devs[0] := Ord(AV_HWDEVICE_TYPE_VAAPI);
      devs[1] := Ord(AV_HWDEVICE_TYPE_CUDA);
      devs[2] := Ord(AV_HWDEVICE_TYPE_QSV);
      devs[3] := Ord(AV_HWDEVICE_TYPE_VULKAN);
    end
  else if (bits and (PF_MAC or PF_IOS)) <> 0 then
    begin
      SetLength(devs, 1);
      devs[0] := Ord(AV_HWDEVICE_TYPE_VIDEOTOOLBOX);
    end
  else if (bits and PF_ANDROID) <> 0 then
    begin
      SetLength(devs, 1);
      devs[0] := Ord(AV_HWDEVICE_TYPE_MEDIACODEC);
    end
  else if (bits and PF_BSD) <> 0 then
    begin
      SetLength(devs, 2);
      devs[0] := Ord(AV_HWDEVICE_TYPE_VAAPI);
      devs[1] := Ord(AV_HWDEVICE_TYPE_CUDA);
    end;

  for i := 0 to High(devs) do
    begin
      if not FFMPEG_GPU_Decoder_HW_Pix_Fmt(ACodec, devs[i], fmt) then
          continue;
      plan.Named_Decoder := '';
      plan.Device_Type := devs[i];
      plan.Pix_Fmt := fmt;
      plan.Vendor := Vendor_Of(devs[i]);
      if Is_Available(devs[i]) then
        begin
          SetLength(ok, n_ok + 1);
          ok[n_ok] := plan;
          inc(n_ok);
        end
      else
        begin
          SetLength(no_, n_no + 1);
          no_[n_no] := plan;
          inc(n_no);
        end;
    end;

  { Named hardware decoders need no AVHWDeviceContext; they are the only path
    on boards where the kernel exposes V4L2-M2M / MMAL / RKMPP. }
  if (bits and (PF_LINUX or PF_ANDROID or PF_OTHER)) <> 0 then
    case ACodec_ID of
      AV_CODEC_ID_H264:
        begin
          Push_Named('h264_v4l2m2m');
          Push_Named('h264_rkmpp');
          Push_Named('h264_mmal');
        end;
      AV_CODEC_ID_HEVC:
        begin
          Push_Named('hevc_v4l2m2m');
          Push_Named('hevc_rkmpp');
        end;
    end;

  { Final order: available devices, then named hardware decoders. Decoders
    behind a refused device are dropped for the same reason as in Order_Plans:
    hardware decoding cannot start without a device context. }
  n := 0;
  SetLength(Result, n_ok + n_named);
  for i := 0 to n_ok - 1 do
    begin
      Result[n] := ok[i];
      inc(n);
    end;
  for i := 0 to n_named - 1 do
    begin
      Result[n] := named[i];
      inc(n);
    end;
end;

{ ------------------------- get_format bookkeeping ------------------------ }

procedure FFMPEG_GPU_Bind_Format(const ACtx: PAVCodecContext;
  const AFmt: TAVPixelFormat);
var
  i, n: Integer;
begin
  if ACtx = nil then
      exit;
  GPU_Pick_Lock.Lock;
  try
      n := Length(GPUPick_Ctx);
      for i := 0 to n - 1 do
          if GPUPick_Ctx[i] = ACtx then
            begin
              GPUPick_Fmt[i] := AFmt;
              exit;
            end;
      SetLength(GPUPick_Ctx, n + 1);
      SetLength(GPUPick_Fmt, n + 1);
      GPUPick_Ctx[n] := ACtx;
      GPUPick_Fmt[n] := AFmt;
  finally
      GPU_Pick_Lock.UnLock;
  end;
end;

procedure FFMPEG_GPU_Unbind_Format(const ACtx: PAVCodecContext);
var
  i, j, n: Integer;
begin
  if ACtx = nil then
      exit;
  GPU_Pick_Lock.Lock;
  try
      n := Length(GPUPick_Ctx);
      for i := 0 to n - 1 do
          if GPUPick_Ctx[i] = ACtx then
            begin
              for j := i to n - 2 do
                begin
                  GPUPick_Ctx[j] := GPUPick_Ctx[j + 1];
                  GPUPick_Fmt[j] := GPUPick_Fmt[j + 1];
                end;
              SetLength(GPUPick_Ctx, n - 1);
              SetLength(GPUPick_Fmt, n - 1);
              exit;
            end;
  finally
      GPU_Pick_Lock.UnLock;
  end;
end;

function FFMPEG_GPU_Get_Format(ACtx: PAVCodecContext;
  AFmts: PAVPixelFormat): TAVPixelFormat;
var
  want: TAVPixelFormat;
  i, n: Integer;
  p: PAVPixelFormat;
begin
  want := AV_PIX_FMT_NONE;
  GPU_Pick_Lock.Lock;
  try
      n := Length(GPUPick_Ctx);
      for i := 0 to n - 1 do
          if GPUPick_Ctx[i] = ACtx then
            begin
              want := GPUPick_Fmt[i];
              break;
            end;
  finally
      GPU_Pick_Lock.UnLock;
  end;

  if (want <> AV_PIX_FMT_NONE) and (AFmts <> nil) then
    begin
      p := AFmts;
      while p^ <> AV_PIX_FMT_NONE do
        begin
          if p^ = want then
              exit(want);
          inc(p);
        end;
    end;

  { Contract: the answer must be one of the offered formats. Nothing matched,
    so take the first entry, which is always the software format. }
  if AFmts <> nil then
      Result := AFmts^
  else
      Result := AV_PIX_FMT_NONE;
end;

function FFMPEG_GPU_Source_Frame(const AFrame: PAVFrame;
  var ASW_Frame: PAVFrame; const AHW_Pix_Fmt: TAVPixelFormat): PAVFrame;
var
  r: Integer;
begin
  Result := AFrame;
  if AFrame = nil then
      exit;
  if (AHW_Pix_Fmt = AV_PIX_FMT_NONE) or (AFrame^.format <> Ord(AHW_Pix_Fmt)) then
      exit; // already a system memory frame
  if not Assigned(av_hwframe_transfer_data) then
    begin
      DoStatus('hardware frame, but av_hwframe_transfer_data is not exported');
      exit(nil);
    end;
  if ASW_Frame = nil then
    begin
      ASW_Frame := av_frame_alloc();
      if ASW_Frame = nil then
          exit(nil);
    end
  else
      av_frame_unref(ASW_Frame);

  r := av_hwframe_transfer_data(ASW_Frame, AFrame, 0);
  if r < 0 then
    begin
      DoStatus('av_hwframe_transfer_data failed: %s', [av_err2str(r)]);
      exit(nil);
    end;
  { Timestamps belong to the picture, not to the buffer. }
  ASW_Frame^.pts := AFrame^.pts;
  ASW_Frame^.best_effort_timestamp := AFrame^.best_effort_timestamp;
  ASW_Frame^.duration := AFrame^.duration;
  Result := ASW_Frame;
end;

initialization

finalization
  if GPUPick_Lock <> nil then
      DisposeObject(GPUPick_Lock);
  if GPU_Device_Lock <> nil then
      DisposeObject(GPU_Device_Lock);

end.
