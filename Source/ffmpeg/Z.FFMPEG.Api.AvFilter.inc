type
  Tfn_avfilter_version = function: Cardinal; cdecl;
  Tfn_avfilter_configuration = function: PAnsiChar; cdecl;
  Tfn_avfilter_license = function: PAnsiChar; cdecl;
  Tfn_av_filter_iterate = function(opaque: PPointer): PAVFilter; cdecl;
  Tfn_avfilter_get_by_name = function(name: PAnsiChar): PAVFilter; cdecl;
  Tfn_avfilter_graph_alloc = function: PAVFilterGraph; cdecl;
  Tfn_avfilter_graph_free = procedure(graph: PPAVFilterGraph); cdecl;
  Tfn_avfilter_graph_create_filter = function(filt_ctx: PPAVFilterContext; filt: PAVFilter; name: PAnsiChar; args: PAnsiChar; opaque: Pointer; graph_ctx: PAVFilterGraph): Integer; cdecl;
  Tfn_avfilter_graph_config = function(graphctx: PAVFilterGraph; log_ctx: Pointer): Integer; cdecl;
  Tfn_avfilter_graph_parse_ptr = function(graph: PAVFilterGraph; filters: PAnsiChar; inputs: PPAVFilterInOut; outputs: PPAVFilterInOut; log_ctx: Pointer): Integer; cdecl;
  Tfn_avfilter_init_str = function(ctx: PAVFilterContext; args: PAnsiChar): Integer; cdecl;
  Tfn_avfilter_free = procedure(filter: PAVFilterContext); cdecl;
  Tfn_av_buffersrc_add_frame = function(ctx: PAVFilterContext; frame: PAVFrame): Integer; cdecl;
  Tfn_av_buffersrc_add_frame_flags = function(buffer_src: PAVFilterContext; frame: PAVFrame; flags: Integer): Integer; cdecl;
  Tfn_av_buffersink_get_frame = function(ctx: PAVFilterContext; frame: PAVFrame): Integer; cdecl;
  Tfn_av_buffersink_get_frame_flags = function(ctx: PAVFilterContext; frame: PAVFrame; flags: Integer): Integer; cdecl;
  Tfn_av_buffersink_set_frame_size = procedure(ctx: PAVFilterContext; frame_size: Cardinal); cdecl;

var
  avfilter_version: Tfn_avfilter_version;
  avfilter_configuration: Tfn_avfilter_configuration;
  avfilter_license: Tfn_avfilter_license;
  av_filter_iterate: Tfn_av_filter_iterate;
  avfilter_get_by_name: Tfn_avfilter_get_by_name;
  avfilter_graph_alloc: Tfn_avfilter_graph_alloc;
  avfilter_graph_free: Tfn_avfilter_graph_free;
  avfilter_graph_create_filter: Tfn_avfilter_graph_create_filter;
  avfilter_graph_config: Tfn_avfilter_graph_config;
  avfilter_graph_parse_ptr: Tfn_avfilter_graph_parse_ptr;
  avfilter_init_str: Tfn_avfilter_init_str;
  avfilter_free: Tfn_avfilter_free;
  av_buffersrc_add_frame: Tfn_av_buffersrc_add_frame;
  av_buffersrc_add_frame_flags: Tfn_av_buffersrc_add_frame_flags;
  av_buffersink_get_frame: Tfn_av_buffersink_get_frame;
  av_buffersink_get_frame_flags: Tfn_av_buffersink_get_frame_flags;
  av_buffersink_set_frame_size: Tfn_av_buffersink_set_frame_size;
