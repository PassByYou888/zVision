{ Hardware accelerated decoding/encoding entry points, libavutil/hwcontext.h
  and libavcodec/codec.h. Kept in its own include so the plain software API in
  Z.FFMPEG.Api.AvUtil.inc stays untouched; the loader treats all of these as
  optional, so a build without a given hwaccel only leaves the pointers nil. }

type
  Tfn_av_hwdevice_iterate_types = function(prev: Integer): Integer; cdecl;
  Tfn_av_hwdevice_get_type_name = function(type_: Integer): PAnsiChar; cdecl;
  Tfn_av_hwdevice_find_type_by_name = function(const name: PAnsiChar): Integer; cdecl;
  Tfn_av_hwdevice_ctx_create = function(device_ctx: PPAVBufferRef; type_: Integer;
    const device: PAnsiChar; opts: PAVDictionary; flags: Integer): Integer; cdecl;
  Tfn_av_hwdevice_ctx_alloc = function(type_: Integer): PAVBufferRef; cdecl;
  Tfn_av_hwdevice_ctx_init = function(ref: PAVBufferRef): Integer; cdecl;
  Tfn_av_hwframe_ctx_alloc = function(device_ctx: PAVBufferRef): PAVBufferRef; cdecl;
  Tfn_av_hwframe_ctx_init = function(ref: PAVBufferRef): Integer; cdecl;
  Tfn_av_hwframe_get_buffer = function(hwframe_ctx: PAVBufferRef; frame: PAVFrame;
    flags: Integer): Integer; cdecl;
  Tfn_av_hwframe_transfer_data = function(dst, src: PAVFrame; flags: Integer): Integer; cdecl;
  Tfn_av_hwframe_transfer_get_formats = function(hwframe_ctx: PAVBufferRef;
    dir: Integer; var formats: PAVPixelFormat; flags: Integer): Integer; cdecl;
  Tfn_avcodec_get_hw_config = function(const codec: PAVCodec; index: Integer): PAVCodecHWConfig; cdecl;

var
  av_hwdevice_iterate_types: Tfn_av_hwdevice_iterate_types;
  av_hwdevice_get_type_name: Tfn_av_hwdevice_get_type_name;
  av_hwdevice_find_type_by_name: Tfn_av_hwdevice_find_type_by_name;
  av_hwdevice_ctx_create: Tfn_av_hwdevice_ctx_create;
  av_hwdevice_ctx_alloc: Tfn_av_hwdevice_ctx_alloc;
  av_hwdevice_ctx_init: Tfn_av_hwdevice_ctx_init;
  av_hwframe_ctx_alloc: Tfn_av_hwframe_ctx_alloc;
  av_hwframe_ctx_init: Tfn_av_hwframe_ctx_init;
  av_hwframe_get_buffer: Tfn_av_hwframe_get_buffer;
  av_hwframe_transfer_data: Tfn_av_hwframe_transfer_data;
  av_hwframe_transfer_get_formats: Tfn_av_hwframe_transfer_get_formats;
  avcodec_get_hw_config: Tfn_avcodec_get_hw_config;
