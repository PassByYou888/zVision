type
  Tfn_swresample_version = function: Cardinal; cdecl;
  Tfn_swresample_configuration = function: PAnsiChar; cdecl;
  Tfn_swresample_license = function: PAnsiChar; cdecl;
  Tfn_swr_alloc = function: PSwrContext; cdecl;
  Tfn_swr_alloc_set_opts2 = function(ps: PPSwrContext; out_ch_layout: PAVChannelLayout; out_sample_fmt: TAVSampleFormat; out_sample_rate: Integer; in_ch_layout: PAVChannelLayout; in_sample_fmt: TAVSampleFormat; in_sample_rate: Integer; log_offset: Integer; log_ctx: Pointer): Integer; cdecl;
  Tfn_swr_init = function(s: PSwrContext): Integer; cdecl;
  Tfn_swr_free = procedure(s: PPSwrContext); cdecl;
  Tfn_swr_close = procedure(s: PSwrContext); cdecl;
  Tfn_swr_convert = function(s: PSwrContext; out_: PPByte; out_count: Integer; in_: PPByte; in_count: Integer): Integer; cdecl;
  Tfn_swr_convert_frame = function(swr: PSwrContext; output: PAVFrame; input: PAVFrame): Integer; cdecl;
  Tfn_swr_config_frame = function(swr: PSwrContext; out_: PAVFrame; in_: PAVFrame): Integer; cdecl;
  Tfn_swr_get_delay = function(s: PSwrContext; base: Int64): Int64; cdecl;
  Tfn_swr_get_out_samples = function(s: PSwrContext; in_samples: Integer): Integer; cdecl;
  Tfn_swr_drop_output = function(s: PSwrContext; count: Integer): Integer; cdecl;

var
  swresample_version: Tfn_swresample_version;
  swresample_configuration: Tfn_swresample_configuration;
  swresample_license: Tfn_swresample_license;
  swr_alloc: Tfn_swr_alloc;
  swr_alloc_set_opts2: Tfn_swr_alloc_set_opts2;
  swr_init: Tfn_swr_init;
  swr_free: Tfn_swr_free;
  swr_close: Tfn_swr_close;
  swr_convert: Tfn_swr_convert;
  swr_convert_frame: Tfn_swr_convert_frame;
  swr_config_frame: Tfn_swr_config_frame;
  swr_get_delay: Tfn_swr_get_delay;
  swr_get_out_samples: Tfn_swr_get_out_samples;
  swr_drop_output: Tfn_swr_drop_output;
