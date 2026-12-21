{ Structure layouts transcribed from the FFmpeg 9.0.2 public headers.
  Field names match the C headers so a diff against them is straightforward.
  Function pointer members are declared as Pointer: this binding never calls
  them, and Pointer keeps the layout identical on every ABI.

  NOTE: this include must stay inside the same "type" section that declares
  the forward pointer aliases in Z.FFMPEG.pas; FPC resolves forward types
  only within one section. }

  { ---- libavutil ------------------------------------------------------ }
  TAVBufferRef = record
    buffer: PAVBuffer;         // backing buffer, owned by the library
    data: PByte;               // start of the referenced data
    size: NativeUInt;          // size of the referenced data in bytes
  end;

  TAVDictionaryEntry = record
    key: PAnsiChar;
    value: PAnsiChar;
  end;

  TAVOption = record
    name: PAnsiChar;
    help: PAnsiChar;
    offset: Integer;
    opt_type: TAVOptionType;   // C field name: type
    default_val: UInt64;       // union { int64_t; double; const char*; AVRational; ... }
    min: Double;
    max: Double;
    flags: Integer;
    unit_: PAnsiChar;          // C field name "unit"; renamed, it is a Pascal keyword
  end;

  TAVClass = record
    class_name: PAnsiChar;
    item_name: Pointer;        // const char *(*item_name)(void *ctx)
    option: PAVOption;
    version: Integer;
    log_level_offset_offset: Integer;
    parent_log_context_offset: Integer;
    category: TAVClassCategory;
    get_category: Pointer;     // AVClassCategory (*get_category)(void *ctx)
    query_ranges: Pointer;     // int (*query_ranges)(AVOptionRanges **, void *, const char *, int)
    child_next: Pointer;       // void *(*child_next)(void *obj, void *prev)
    child_class_iterate: Pointer; // const AVClass *(*child_class_iterate)(void **iter)
    state_flags_offset: Integer;
  end;

  TAVChannelCustom = record
    id: TAVChannel;
    name: array[0..15] of AnsiChar;
    opaque: Pointer;
  end;

  TAVChannelLayout = record
    order: TAVChannelOrder;
    nb_channels: Integer;
    // C: union { uint64_t mask; AVChannelCustom *map; } u;
    // Kept as one 64 bit value so the layout stays exact; helper accessors
    // AVChannelLayout_Mask / AVChannelLayout_Map expose the two views.
    u: UInt64;
    opaque: Pointer;
  end;

  TAVComponentDescriptor = record
    plane: Integer;
    step: Integer;
    offset: Integer;
    shift: Integer;
    depth: Integer;
  end;

  TAVPixFmtDescriptor = record
    name: PAnsiChar;
    nb_components: Byte;
    log2_chroma_w: Byte;
    log2_chroma_h: Byte;
    flags: UInt64;
    comp: array[0..3] of TAVComponentDescriptor;
    alias: PAnsiChar;
  end;

  TAVFrameSideData = record
    type_: Integer;            // enum AVFrameSideDataType
    data: PByte;
    size: NativeUInt;
    metadata: PAVDictionary;
    buf: PAVBufferRef;
  end;

  TAVFrame = record
    data: array[0..AV_NUM_DATA_POINTERS - 1] of PByte;
    linesize: array[0..AV_NUM_DATA_POINTERS - 1] of Integer;
    extended_data: PPByte;
    width: Integer;
    height: Integer;
    nb_samples: Integer;
    format: Integer;           // AVPixelFormat for video, AVSampleFormat for audio
    pict_type: TAVPictureType;
    sample_aspect_ratio: TAVRational;
    pts: Int64;
    pkt_dts: Int64;
    time_base: TAVRational;
    quality: Integer;
    opaque: Pointer;
    repeat_pict: Integer;
    sample_rate: Integer;
    buf: array[0..AV_NUM_DATA_POINTERS - 1] of PAVBufferRef;
    extended_buf: PPAVBufferRef;
    nb_extended_buf: Integer;
    side_data: PPAVFrameSideData;
    nb_side_data: Integer;
    flags: Integer;            // AV_FRAME_FLAG_*
    color_range: TAVColorRange;
    color_primaries: TAVColorPrimaries;
    color_trc: TAVColorTransferCharacteristic;
    colorspace: TAVColorSpace;
    chroma_location: TAVChromaLocation;
    best_effort_timestamp: Int64;
    metadata: PAVDictionary;
    decode_error_flags: Integer;
    hw_frames_ctx: PAVBufferRef;
    opaque_ref: PAVBufferRef;
    crop_top: NativeUInt;
    crop_bottom: NativeUInt;
    crop_left: NativeUInt;
    crop_right: NativeUInt;
    private_ref: Pointer;
    ch_layout: TAVChannelLayout;
    duration: Int64;
    alpha_mode: TAVAlphaMode;
  end;

  { ---- libavcodec ----------------------------------------------------- }
  TRcOverride = record
    start_frame: Integer;
    end_frame: Integer;
    qscale: Integer;
    quality_factor: Single;
  end;

  TAVProfile = record
    profile: Integer;
    name: PAnsiChar;
  end;

  TAVCodecDescriptor = record
    id: TAVCodecID;
    type_: TAVMediaType;       // C field name: type
    name: PAnsiChar;
    long_name: PAnsiChar;
    props: Integer;
    mime_types: PPAnsiChar;
    profiles: PAVProfile;
  end;

  TAVCodec = record
    name: PAnsiChar;
    long_name: PAnsiChar;
    type_: TAVMediaType;       // C field name: type
    id: TAVCodecID;
    capabilities: Integer;
    max_lowres: Byte;
    priv_class: PAVClass;
    profiles: PAVProfile;
    wrapper_name: PAnsiChar;
  end;

  TAVPacketSideData = record
    data: PByte;
    size: NativeUInt;
    type_: Integer;            // enum AVPacketSideDataType
  end;

  TAVPacket = record
    buf: PAVBufferRef;
    pts: Int64;
    dts: Int64;
    data: PByte;
    size: Integer;
    stream_index: Integer;
    flags: Integer;
    side_data: PAVPacketSideData;
    side_data_elems: Integer;
    duration: Int64;
    pos: Int64;
    opaque: Pointer;
    opaque_ref: PAVBufferRef;
    time_base: TAVRational;
  end;

  TAVCodecParameters = record
    codec_type: TAVMediaType;
    codec_id: TAVCodecID;
    codec_tag: Cardinal;
    extradata: PByte;
    extradata_size: Integer;
    coded_side_data: PAVPacketSideData;
    nb_coded_side_data: Integer;
    format: Integer;
    bit_rate: Int64;
    bits_per_coded_sample: Integer;
    bits_per_raw_sample: Integer;
    profile: Integer;
    level: Integer;
    width: Integer;
    height: Integer;
    sample_aspect_ratio: TAVRational;
    framerate: TAVRational;
    field_order: TAVFieldOrder;
    color_range: TAVColorRange;
    color_primaries: TAVColorPrimaries;
    color_trc: TAVColorTransferCharacteristic;
    color_space: TAVColorSpace;
    chroma_location: TAVChromaLocation;
    video_delay: Integer;
    ch_layout: TAVChannelLayout;
    sample_rate: Integer;
    block_align: Integer;
    frame_size: Integer;
    initial_padding: Integer;
    trailing_padding: Integer;
    seek_preroll: Integer;
    alpha_mode: TAVAlphaMode;
  end;
  PPAVCodecParameters = ^PAVCodecParameters;

  TAVCodecContext = record
    av_class: PAVClass;
    log_level_offset: Integer;
    codec_type: TAVMediaType;
    codec: PAVCodec;
    codec_id: TAVCodecID;
    codec_tag: Cardinal;
    priv_data: Pointer;
    internal: PAVCodecInternal;
    opaque: Pointer;
    bit_rate: Int64;
    flags: Integer;
    flags2: Integer;
    extradata: PByte;
    extradata_size: Integer;
    time_base: TAVRational;
    pkt_timebase: TAVRational;
    framerate: TAVRational;
    delay: Integer;
    width: Integer;
    height: Integer;
    coded_width: Integer;
    coded_height: Integer;
    sample_aspect_ratio: TAVRational;
    pix_fmt: TAVPixelFormat;
    sw_pix_fmt: TAVPixelFormat;
    color_primaries: TAVColorPrimaries;
    color_trc: TAVColorTransferCharacteristic;
    colorspace: TAVColorSpace;
    color_range: TAVColorRange;
    chroma_sample_location: TAVChromaLocation;
    field_order: TAVFieldOrder;
    refs: Integer;
    has_b_frames: Integer;
    slice_flags: Integer;
    draw_horiz_band: Pointer;
    get_format: Pointer;
    max_b_frames: Integer;
    b_quant_factor: Single;
    b_quant_offset: Single;
    i_quant_factor: Single;
    i_quant_offset: Single;
    lumi_masking: Single;
    temporal_cplx_masking: Single;
    spatial_cplx_masking: Single;
    p_masking: Single;
    dark_masking: Single;
    nsse_weight: Integer;
    me_cmp: Integer;
    me_sub_cmp: Integer;
    mb_cmp: Integer;
    ildct_cmp: Integer;
    dia_size: Integer;
    last_predictor_count: Integer;
    me_pre_cmp: Integer;
    pre_dia_size: Integer;
    me_subpel_quality: Integer;
    me_range: Integer;
    mb_decision: Integer;
    intra_matrix: PWord;
    inter_matrix: PWord;
    chroma_intra_matrix: PWord;
    intra_dc_precision: Integer;
    mb_lmin: Integer;
    mb_lmax: Integer;
    bidir_refine: Integer;
    keyint_min: Integer;
    gop_size: Integer;
    mv0_threshold: Integer;
    slices: Integer;
    sample_rate: Integer;
    sample_fmt: TAVSampleFormat;
    ch_layout: TAVChannelLayout;
    frame_size: Integer;
    block_align: Integer;
    cutoff: Integer;
    audio_service_type: TAVAudioServiceType;
    request_sample_fmt: TAVSampleFormat;
    initial_padding: Integer;
    trailing_padding: Integer;
    seek_preroll: Integer;
    get_buffer2: Pointer;
    bit_rate_tolerance: Integer;
    global_quality: Integer;
    compression_level: Integer;
    qcompress: Single;
    qblur: Single;
    qmin: Integer;
    qmax: Integer;
    max_qdiff: Integer;
    rc_buffer_size: Integer;
    rc_override_count: Integer;
    rc_override: PRcOverride;
    rc_max_rate: Int64;
    rc_min_rate: Int64;
    rc_max_available_vbv_use: Single;
    rc_min_vbv_overflow_use: Single;
    rc_initial_buffer_occupancy: Integer;
    trellis: Integer;
    stats_out: PAnsiChar;
    stats_in: PAnsiChar;
    workaround_bugs: Integer;
    strict_std_compliance: Integer;
    error_concealment: Integer;
    debug: Integer;
    err_recognition: Integer;
    hwaccel: PAVHWAccel;
    hwaccel_context: Pointer;
    hw_frames_ctx: PAVBufferRef;
    hw_device_ctx: PAVBufferRef;
    hwaccel_flags: Integer;
    extra_hw_frames: Integer;
    error: array[0..AV_NUM_DATA_POINTERS - 1] of UInt64;
    dct_algo: Integer;
    idct_algo: Integer;
    bits_per_coded_sample: Integer;
    bits_per_raw_sample: Integer;
    thread_count: Integer;
    thread_type: Integer;
    active_thread_type: Integer;
    execute: Pointer;
    execute2: Pointer;
    profile: Integer;
    level: Integer;
    skip_loop_filter: TAVDiscard;
    skip_idct: TAVDiscard;
    skip_frame: TAVDiscard;
    skip_alpha: Integer;
    skip_top: Integer;
    skip_bottom: Integer;
    lowres: Integer;
    codec_descriptor: PAVCodecDescriptor;
    sub_charenc: PAnsiChar;
    sub_charenc_mode: Integer;
    subtitle_header_size: Integer;
    subtitle_header: PByte;
    dump_separator: PByte;
    codec_whitelist: PAnsiChar;
    coded_side_data: PAVPacketSideData;
    nb_coded_side_data: Integer;
    export_side_data: Integer;
    max_pixels: Int64;
    apply_cropping: Integer;
    discard_damaged_percentage: Integer;
    max_samples: Int64;
    get_encode_buffer: Pointer;
    frame_num: Int64;
    side_data_prefer_packet: PInteger;
    nb_side_data_prefer_packet: Cardinal;
    decoded_side_data: PPAVFrameSideData;
    nb_decoded_side_data: Integer;
    alpha_mode: TAVAlphaMode;
  end;

  { ---- libavformat ---------------------------------------------------- }
  TAVIOInterruptCB = record
    callback: Pointer;         // int (*callback)(void *opaque)
    opaque: Pointer;
  end;
  PAVIOInterruptCB = ^TAVIOInterruptCB;

  TAVChapter = record
    id: Int64;
    time_base: TAVRational;
    start: Int64;
    end_: Int64;               // C field name: end
    metadata: PAVDictionary;
  end;

  TAVStream = record
    av_class: PAVClass;
    index: Integer;
    id: Integer;
    codecpar: PAVCodecParameters;
    priv_data: Pointer;
    time_base: TAVRational;
    start_time: Int64;
    duration: Int64;
    nb_frames: Int64;
    disposition: Integer;
    discard: TAVDiscard;
    sample_aspect_ratio: TAVRational;
    metadata: PAVDictionary;
    avg_frame_rate: TAVRational;
    attached_pic: TAVPacket;
    event_flags: Integer;
    r_frame_rate: TAVRational;
    pts_wrap_bits: Integer;
  end;

  TAVInputFormat = record
    name: PAnsiChar;
    long_name: PAnsiChar;
    flags: Integer;
    extensions: PAnsiChar;
    codec_tag: Pointer;        // const struct AVCodecTag * const *
    priv_class: PAVClass;
    mime_type: PAnsiChar;
  end;

  TAVOutputFormat = record
    name: PAnsiChar;
    long_name: PAnsiChar;
    mime_type: PAnsiChar;
    extensions: PAnsiChar;
    audio_codec: TAVCodecID;
    video_codec: TAVCodecID;
    subtitle_codec: TAVCodecID;
    flags: Integer;
    codec_tag: Pointer;        // const struct AVCodecTag * const *
    priv_class: PAVClass;
  end;

  TAVFormatContext = record
    av_class: PAVClass;
    iformat: PAVInputFormat;
    oformat: PAVOutputFormat;
    priv_data: Pointer;
    pb: PAVIOContext;
    ctx_flags: Integer;
    nb_streams: Cardinal;
    streams: PPAVStream;
    nb_stream_groups: Cardinal;
    stream_groups: PPAVStreamGroup;
    nb_chapters: Cardinal;
    chapters: PPAVChapter;
    url: PAnsiChar;
    start_time: Int64;
    duration: Int64;
    bit_rate: Int64;
    packet_size: Cardinal;
    max_delay: Integer;
    flags: Integer;
    probesize: Int64;
    max_analyze_duration: Int64;
    key: PByte;
    keylen: Integer;
    nb_programs: Cardinal;
    programs: PPAVProgram;
    video_codec_id: TAVCodecID;
    audio_codec_id: TAVCodecID;
    subtitle_codec_id: TAVCodecID;
    data_codec_id: TAVCodecID;
    metadata: PAVDictionary;
    start_time_realtime: Int64;
    fps_probe_size: Integer;
    error_recognition: Integer;
    interrupt_callback: TAVIOInterruptCB;
    debug: Integer;
    max_streams: Integer;
    max_index_size: Cardinal;
    max_picture_buffer: Cardinal;
    max_interleave_delta: Int64;
    max_ts_probe: Integer;
    max_chunk_duration: Integer;
    max_chunk_size: Integer;
    max_probe_packets: Integer;
    strict_std_compliance: Integer;
    event_flags: Integer;
    avoid_negative_ts: Integer;
    audio_preload: Integer;
    use_wallclock_as_timestamps: Integer;
    skip_estimate_duration_from_pts: Integer;
    avio_flags: Integer;
    duration_estimation_method: TAVDurationEstimationMethod;
    skip_initial_bytes: Int64;
    correct_ts_overflow: Cardinal;
    seek2any: Integer;
    flush_packets: Integer;
    probe_score: Integer;
    format_probesize: Integer;
    codec_whitelist: PAnsiChar;
    format_whitelist: PAnsiChar;
    protocol_whitelist: PAnsiChar;
    protocol_blacklist: PAnsiChar;
    io_repositioned: Integer;
    video_codec: PAVCodec;
    audio_codec: PAVCodec;
    subtitle_codec: PAVCodec;
    data_codec: PAVCodec;
    metadata_header_padding: Integer;
    opaque: Pointer;
    control_message_cb: Pointer;
    output_ts_offset: Int64;
    dump_separator: PByte;
    io_open: Pointer;
    io_close2: Pointer;
    duration_probesize: Int64;
    name: PAnsiChar;
  end;

  TAVIOContext = record
    av_class: PAVClass;
    buffer: PByte;
    buffer_size: Integer;
    buf_ptr: PByte;
    buf_end: PByte;
    opaque: Pointer;
    read_packet: Pointer;
    write_packet: Pointer;
    seek: Pointer;
    pos: Int64;
    eof_reached: Integer;
    error: Integer;
    write_flag: Integer;
    max_packet_size: Integer;
    min_packet_size: Integer;
    checksum: TCLong;          // unsigned long: 32 bit on Windows, 64 bit on LP64
    checksum_ptr: PByte;
    update_checksum: Pointer;
    read_pause: Pointer;
    read_seek: Pointer;
    seekable: Integer;
    direct: Integer;
    protocol_whitelist: PAnsiChar;
    protocol_blacklist: PAnsiChar;
    write_data_type: Pointer;
    ignore_boundary_point: Integer;
    buf_ptr_max: PByte;
    bytes_read: Int64;
    bytes_written: Int64;
  end;

  TAVDeviceInfo = record
    device_name: PAnsiChar;
    device_description: PAnsiChar;
    media_types: ^TAVMediaType;
    nb_media_types: Integer;
  end;

  TAVDeviceInfoList = record
    devices: ^PAVDeviceInfo;
    nb_devices: Integer;
    default_device: Integer;
  end;

  { libavfilter/graphparser: linked list node used by avfilter_graph_parse*.
    It is a public structure, so it is mirrored instead of being opaque. }
  TAVFilterInOut = record
    name: PAnsiChar;               // unique name of the pad, owned by the caller
    filter_ctx: PAVFilterContext;  // filter the pad belongs to
    pad_idx: Integer;              // index of the pad
    next_: ^TAVFilterInOut;        // C field name "next"
  end;
  PAVFilterInOut  = ^TAVFilterInOut;
  PPAVFilterInOut = ^PAVFilterInOut;
  { ---- libavutil/hwcontext.h ------------------------------------------ }
  { AVHWDeviceContext is only ever handed around as an opaque buffer ref
    payload; the two fields read here are `type` and, for logging, nothing
    else. Layout transcribed from the 9.0.2 header (note: no `internal`
    member any more, `type` is the second field). }
  TAVHWDeviceContext = record
    av_class: PAVClass;
    type_: Integer;            // C field name: type
    hwctx: Pointer;
    free: Pointer;
    user_opaque: Pointer;
  end;

  { AVHWFramesContext: the fields up to `height` are the ones a caller must
    fill in before av_hwframe_ctx_init(); everything after is library owned. }
  TAVHWFramesContext = record
    av_class: PAVClass;
    device_ref: PAVBufferRef;
    device_ctx: PAVHWDeviceContext;
    hwctx: Pointer;
    free: Pointer;
    user_opaque: Pointer;
    pool: Pointer;
    initial_pool_size: Integer;
    format: TAVPixelFormat;
    sw_format: TAVPixelFormat;
    width: Integer;
    height: Integer;
  end;

  { ---- libavcodec/codec.h: hw configuration ---------------------------- }
  TAVCodecHWConfig = record
    pix_fmt: TAVPixelFormat;
    methods: Integer;
    device_type: Integer;      // TAVHWDeviceType
  end;
