type
  Tfn_swscale_version = function: Cardinal; cdecl;
  Tfn_swscale_configuration = function: PAnsiChar; cdecl;
  Tfn_swscale_license = function: PAnsiChar; cdecl;
  Tfn_sws_getContext = function(srcW: Integer; srcH: Integer; srcFormat: TAVPixelFormat; dstW: Integer; dstH: Integer; dstFormat: TAVPixelFormat; flags: Integer; srcFilter: PSwsFilter; dstFilter: PSwsFilter; param: PDouble): PSwsContext; cdecl;
  Tfn_sws_freeContext = procedure(swsContext: PSwsContext); cdecl;
  Tfn_sws_scale = function(c: PSwsContext; srcSlice: PPByte; srcStride: PInteger; srcSliceY: Integer; srcSliceH: Integer; dst: PPByte; dstStride: PInteger): Integer; cdecl;
  Tfn_sws_scale_frame = function(c: PSwsContext; dst: PAVFrame; src: PAVFrame): Integer; cdecl;
  Tfn_sws_alloc_context = function: PSwsContext; cdecl;
  Tfn_sws_free_context = procedure(ctx: PPSwsContext); cdecl;
  Tfn_sws_getCachedContext = function(context: PSwsContext; srcW: Integer; srcH: Integer; srcFormat: TAVPixelFormat; dstW: Integer; dstH: Integer; dstFormat: TAVPixelFormat; flags: Integer; srcFilter: PSwsFilter; dstFilter: PSwsFilter; param: PDouble): PSwsContext; cdecl;
  Tfn_sws_init_context = function(sws_context: PSwsContext; srcFilter: PSwsFilter; dstFilter: PSwsFilter): Integer; cdecl;
  Tfn_sws_isSupportedInput = function(pix_fmt: TAVPixelFormat): Integer; cdecl;
  Tfn_sws_isSupportedOutput = function(pix_fmt: TAVPixelFormat): Integer; cdecl;
  Tfn_sws_getCoefficients = function(colorspace: Integer): PInteger; cdecl;
  Tfn_sws_setColorspaceDetails = function(c: PSwsContext; inv_table: PInteger; srcRange: Integer; table: PInteger; dstRange: Integer; brightness: Integer; contrast: Integer; saturation: Integer): Integer; cdecl;
  Tfn_sws_getColorspaceDetails = function(c: PSwsContext; inv_table: PPInteger; srcRange: PInteger; table: PPInteger; dstRange: PInteger; brightness: PInteger; contrast: PInteger; saturation: PInteger): Integer; cdecl;

var
  swscale_version: Tfn_swscale_version;
  swscale_configuration: Tfn_swscale_configuration;
  swscale_license: Tfn_swscale_license;
  sws_getContext: Tfn_sws_getContext;
  sws_freeContext: Tfn_sws_freeContext;
  sws_scale: Tfn_sws_scale;
  sws_scale_frame: Tfn_sws_scale_frame;
  sws_alloc_context: Tfn_sws_alloc_context;
  sws_free_context: Tfn_sws_free_context;
  sws_getCachedContext: Tfn_sws_getCachedContext;
  sws_init_context: Tfn_sws_init_context;
  sws_isSupportedInput: Tfn_sws_isSupportedInput;
  sws_isSupportedOutput: Tfn_sws_isSupportedOutput;
  sws_getCoefficients: Tfn_sws_getCoefficients;
  sws_setColorspaceDetails: Tfn_sws_setColorspaceDetails;
  sws_getColorspaceDetails: Tfn_sws_getColorspaceDetails;
