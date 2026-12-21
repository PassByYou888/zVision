{ ****************************************************************************** }
{ * Z.FFMPEG - FFmpeg 9.0.2 dynamic binding                                    * }
{ ****************************************************************************** }
(*
 * This unit is a fresh transcription of the FFmpeg 9.0.2 public C ABI.
 * Every structure layout, enumeration value and function signature below was
 * derived from the reference headers of release 9.0.2, not from the previous
 * 4.0-based revision of this unit.
 *
 * Design notes
 * ------------
 * 1. All libraries are loaded at run time (API_Dynamic). Nothing is linked
 *    statically, so the same binary works with any 9.x shared build.
 * 2. The loader is tolerant: a function that a particular build does not
 *    export is left nil and recorded in the missing list instead of aborting
 *    the whole load. Callers should test FFMPEG_Function_Available before
 *    using an optional entry point.
 * 3. Inline-only helpers of the C headers (av_q2d, av_make_q, avio_tell, ...)
 *    are implemented in Pascal because they are not exported by the DLLs.
 * 4. Structures keep the C field names so that they can be compared line by
 *    line against the headers during maintenance.
 *
 * Licence: LGPL 2.1 or later, matching FFmpeg itself.
 *)
unit Z.FFMPEG;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$PACKENUM 4}      // 4 byte enums, like every C compiler used by FFmpeg
  {$PACKRECORDS C}   // C compatible record alignment
  {$H+}
{$ELSE}
  {$MINENUMSIZE 4}
  {$LEGACYIFEND ON}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Math
{$IFDEF FPC}
  , Dynlibs
{$ELSE}
  {$IFDEF MSWINDOWS}, Winapi.Windows{$ENDIF}
{$ENDIF}
  ;

const
  { Release the binding was derived from. }
  FFMPEG_REFERENCE_RELEASE = '9.0.2';

  { Library versions of that release, taken from libXXX/version.h. }
  LIBAVUTIL_VERSION_MAJOR      = 61;
  LIBAVUTIL_VERSION_MINOR      = 1;
  LIBAVUTIL_VERSION_MICRO      = 102;
  LIBAVCODEC_VERSION_MAJOR     = 63;
  LIBAVCODEC_VERSION_MINOR     = 1;
  LIBAVCODEC_VERSION_MICRO     = 102;
  LIBAVFORMAT_VERSION_MAJOR    = 63;
  LIBAVFORMAT_VERSION_MINOR    = 1;
  LIBAVFORMAT_VERSION_MICRO    = 102;
  LIBAVFILTER_VERSION_MAJOR    = 12;
  LIBAVFILTER_VERSION_MINOR    = 1;
  LIBAVFILTER_VERSION_MICRO    = 102;
  LIBAVDEVICE_VERSION_MAJOR    = 63;
  LIBAVDEVICE_VERSION_MINOR    = 1;
  LIBAVDEVICE_VERSION_MICRO    = 102;
  LIBSWSCALE_VERSION_MAJOR     = 10;
  LIBSWSCALE_VERSION_MINOR     = 1;
  LIBSWSCALE_VERSION_MICRO     = 102;
  LIBSWRESAMPLE_VERSION_MAJOR  = 7;
  LIBSWRESAMPLE_VERSION_MINOR  = 1;
  LIBSWRESAMPLE_VERSION_MICRO  = 102;

  { Numeric constants parsed from the headers. }
{$I Z.FFMPEG.Const.inc}

  { AV_CH_* masks and AV_CH_LAYOUT_* layouts. }
{$I Z.FFMPEG.Channel.inc}

{$IFNDEF FPC}
type
  NativeUInt = UIntPtr;
  PNativeUInt = ^NativeUInt;
{$ENDIF}

type
  { ---- Basic scalar aliases used throughout the ABI ---------------------- }
  cuint8  = Byte;
  cint8   = ShortInt;
  cuint16 = Word;
  cint16  = SmallInt;
  cuint32 = Cardinal;
  cint32  = Integer;
  cuint64 = UInt64;
  cint64  = Int64;

  { C 'long' is 32 bit on Windows (LLP64) and 64 bit on Linux/macOS (LP64).
    It changes the layout of AVIOContext, so it must not be flattened. }
{$IFDEF MSWINDOWS}
  TCLong = LongWord;
{$ELSE}
  TCLong = NativeUInt;
{$ENDIF}

  PByteArray = ^TByteArray;
  TByteArray = array[0..0] of Byte;

  PPByte   = ^PByte;
  PPAnsiChar = ^PAnsiChar;

  PInteger  = ^Integer;
  PPInteger = ^PInteger;
  PSingle   = ^Single;
  PDouble   = ^Double;
  PWord     = ^Word;
  PInt64    = ^Int64;
  PUInt64   = ^UInt64;
  PPointer  = ^Pointer;

  { ---- Rational -------------------------------------------------------- }
  TAVRational = record
    num: Integer;   // numerator
    den: Integer;   // denominator, never zero in a valid value
  end;
  PAVRational = ^TAVRational;
  TAVRationalArray = array[0..15] of TAVRational;
  PAVRationalArray = ^TAVRationalArray;

  { ---- Enumerations (generated from the headers) ---------------------- }
{$I Z.FFMPEG.Enum.inc}

  { ---- Forward declarations ------------------------------------------- }
  PAVBuffer         = ^TAVBuffer;
  PAVBufferRef      = ^TAVBufferRef;
  PPAVBufferRef     = ^PAVBufferRef;
  PAVDictionary     = ^TAVDictionary;
  PPAVDictionary    = ^PAVDictionary;
  PAVDictionaryEntry = ^TAVDictionaryEntry;
  PAVClass          = ^TAVClass;
  PAVOption         = ^TAVOption;
  PAVOptionRanges   = ^TAVOptionRanges;
  PAVFrame          = ^TAVFrame;
  PPAVFrame         = ^PAVFrame;
  PAVFrameSideData  = ^TAVFrameSideData;
  PPAVFrameSideData = ^PAVFrameSideData;
  PAVChannelLayout  = ^TAVChannelLayout;
  PAVChannelCustom  = ^TAVChannelCustom;
  PAVPixFmtDescriptor = ^TAVPixFmtDescriptor;
  PAVCodec          = ^TAVCodec;
  PPAVCodec         = ^PAVCodec;
  PAVCodecContext   = ^TAVCodecContext;
  PPAVCodecContext  = ^PAVCodecContext;
  PAVCodecParameters = ^TAVCodecParameters;
  PAVCodecDescriptor = ^TAVCodecDescriptor;
  PAVProfile        = ^TAVProfile;
  PAVPacket         = ^TAVPacket;
  PPAVPacket        = ^PAVPacket;
  PAVPacketSideData = ^TAVPacketSideData;
  PAVCodecParserContext = ^TAVCodecParserContext;
  PAVHWAccel        = ^TAVHWAccel;
  PAVCodecInternal  = ^TAVCodecInternal;
  PRcOverride       = ^TRcOverride;
  PAVStream         = ^TAVStream;
  PPAVStream        = ^PAVStream;
  PAVFormatContext  = ^TAVFormatContext;
  PPAVFormatContext = ^PAVFormatContext;
  PAVInputFormat    = ^TAVInputFormat;
  PAVOutputFormat   = ^TAVOutputFormat;
  PPAVInputFormat   = ^PAVInputFormat;
  PPAVOutputFormat  = ^PAVOutputFormat;
  PAVIOContext      = ^TAVIOContext;
  PPAVIOContext     = ^PAVIOContext;
  PAVChapter        = ^TAVChapter;
  PPAVChapter       = ^PAVChapter;
  PAVProgram        = ^TAVProgram;
  PPAVProgram       = ^PAVProgram;
  PAVStreamGroup    = ^TAVStreamGroup;
  PPAVStreamGroup   = ^PAVStreamGroup;
  PAVFilter         = ^TAVFilter;
  PAVFilterContext  = ^TAVFilterContext;
  PPAVFilterContext = ^PAVFilterContext;
  PAVFilterGraph    = ^TAVFilterGraph;
  PAVFilterLink     = ^TAVFilterLink;
  PAVFilterPad      = ^TAVFilterPad;
  PAVCodecTag       = ^TAVCodecTag;
  PSwsContext       = ^TSwsContext;
  PPSwsContext      = ^PSwsContext;
  PSwrContext       = ^TSwrContext;
  PPSwrContext      = ^PSwrContext;
  PSwsFilter        = ^TSwsFilter;
  PSwsVector        = ^TSwsVector;
  PAVDeviceInfoList = ^TAVDeviceInfoList;
  PAVDeviceInfo     = ^TAVDeviceInfo;
  PPAVDeviceInfoList = ^PAVDeviceInfoList;
  PPAVFilterGraph   = ^PAVFilterGraph;
  PAVSampleFormat   = ^TAVSampleFormat;
  { Pointer to the pixel format enumeration. C code passes AVPixelFormat* to
    avcodec_get_supported_config() and to the older av_image_* helpers, so the
    type is part of the public ABI surface. }
  PAVPixelFormat    = ^TAVPixelFormat;
  { Hardware context surfaces: AVHWFramesContext and AVCodecHWConfig are read
    and written by the GPU layer, so they are not opaque. }
  PAVHWDeviceContext = ^TAVHWDeviceContext;
  PAVHWFramesContext = ^TAVHWFramesContext;
  PAVCodecHWConfig  = ^TAVCodecHWConfig;

  { ---- Enumeration types that are anonymous typedefs in C -------------- }
  // (all named enums are in Z.FFMPEG.Enum.inc)

  { ---- Opaque types --------------------------------------------------- }
  { These are only used through pointers; their contents belong to the
    libraries and must not be inspected. }
  TAVBuffer = record end;
  TAVDictionary = record end;
  TAVOptionRanges = record end;
  TAVCodecInternal = record end;
  TAVHWAccel = record end;
  TAVProgram = record end;
  TAVStreamGroup = record end;
  TAVCodecTag = record end;
  TAVCodecParserContext = record end;
  TSwsContext = record end;
  TSwsFilter = record end;
  TSwsVector = record end;
  TSwrContext = record end;
  TAVFilter = record end;
  TAVFilterContext = record end;
  TAVFilterGraph = record end;
  TAVFilterLink = record end;
  TAVFilterPad = record end;

  { ---- Structures mirrored from the FFmpeg 9.0.2 headers ---------------- }
{$I Z.FFMPEG.Structs.inc}

  { ---- Library entry points -------------------------------------------- }
  { Every public C function is declared as a typed variable. The loader
    assigns real addresses at run time, so a missing symbol only makes that
    single variable nil instead of aborting the whole unit. }
{$I Z.FFMPEG.Api.AvUtil.inc}
{$I Z.FFMPEG.Api.Hw.inc}
{$I Z.FFMPEG.Api.AvCodec.inc}
{$I Z.FFMPEG.Api.AvFormat.inc}
{$I Z.FFMPEG.Api.AvFilter.inc}
{$I Z.FFMPEG.Api.AvDevice.inc}
{$I Z.FFMPEG.Api.SwScale.inc}
{$I Z.FFMPEG.Api.SwResample.inc}

  { ---- Loader API ------------------------------------------------------ }

type
  TFFmpegLibrary = (flAvUtil, flAvCodec, flAvFormat, flAvFilter, flAvDevice,
    flSwScale, flSwResample);

const
  FFmpegLibraryBaseName: array[TFFmpegLibrary] of string = (
    'avutil', 'avcodec', 'avformat', 'avfilter', 'avdevice', 'swscale', 'swresample');
  FFmpegLibraryMajor: array[TFFmpegLibrary] of Integer = (
    LIBAVUTIL_VERSION_MAJOR, LIBAVCODEC_VERSION_MAJOR, LIBAVFORMAT_VERSION_MAJOR,
    LIBAVFILTER_VERSION_MAJOR, LIBAVDEVICE_VERSION_MAJOR,
    LIBSWSCALE_VERSION_MAJOR, LIBSWRESAMPLE_VERSION_MAJOR);

type
  { Handle of one FFmpeg shared library. }
  TFFmpegLibHandle = NativeUInt;

var
  { True when at least the mandatory libraries are loaded. }
  FFmpeg_Loaded: Boolean = False;
  { Directory the libraries were loaded from ('' means the OS search path). }
  FFmpeg_Library_Path: string = '';
  { Names of the entry points that could not be resolved during the last load. }
  FFmpeg_Missing_Functions: TStringList = nil;
  { Human readable log of the last load attempt (one line per library). }
  FFmpeg_Load_Log: TStringList = nil;
  { Suppresses log writes for the implicit probe the unit runs at startup, so a
    program that later loads with an explicit directory does not report the
    probe's EN_MOD_NOT_FOUND lines as if the real load had failed. }
  FFmpeg_Quiet_Load: Boolean = False;

/// Load every FFmpeg library. ALibraryPath may be a directory (with trailing
/// separator) or empty to use the platform search path.
function Load_ffmpeg(ALibraryPath: string): Boolean; overload;
function Load_ffmpeg: Boolean; overload;
procedure Free_ffmpeg;
function FFMPEGOK: Boolean;
{ True when at least one library had to be opened at an older major than the
  binding was generated for. A caller that wants to trust the numbers should
  read this before believing a load was clean. }
var
  FFmpeg_Major_Drift: Boolean = False;
/// Major version the given library was actually opened at, 0 when missing.
function FFmpeg_Major_Of(ALib: TFFmpegLibrary): Integer;
/// File name the given library was actually opened from ('' when missing).
function FFmpeg_File_Of(ALib: TFFmpegLibrary): string;
/// Full file name of one library for the current platform.
function FFmpegLibraryFileName(ALib: TFFmpegLibrary): string;
/// Address of an already resolved entry point, or nil.
function FFmpeg_Function_Available(const AName: string): Boolean;
/// Emulated inline helper: av_q2d.
function av_q2d(const AQ: TAVRational): Double;
/// Emulated inline helper: av_make_q.
function av_make_q(ANum, ADen: Integer): TAVRational;
/// Emulated inline helper: av_cmp_q.
function av_cmp_q(const AA, AB: TAVRational): Integer;
/// Emulated inline helper: avio_tell.
function avio_tell(AStream: PAVIOContext): Int64;
/// Emulated inline helper: av_err2str.
function av_err2str(ACode: Integer): string;

{ ---- Array access helpers ----------------------------------------------
  C exposes pointer arrays (AVFormatContext.streams, .chapters, .programs and
  friends). Indexing those through Pascal pointers requires $POINTERMATH,
  which the binding deliberately does not force on the including unit, so
  these helpers do the pointer arithmetic once, here. }
{ Address of a frame's data[] / linesize[] array, for sws_scale and similar
  calls. Delphi rejects @frame^.data (array of pointers) where PPByte is
  expected; the address of element 0 is legal in both compilers. }
function av_frame_data_ptr(const AFrame: PAVFrame): PPByte; inline;
function av_frame_line_ptr(const AFrame: PAVFrame): PInteger; inline;
function av_ptr_array_get(ABase: Pointer; AIndex: Integer): Pointer;
function av_stream_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVStream;
function av_chapter_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVChapter;
function av_program_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVProgram;

implementation

{$I Z.FFMPEG.Loader.inc}

function av_q2d(const AQ: TAVRational): Double;
begin
  Result := AQ.num / AQ.den;
end;

function av_make_q(ANum, ADen: Integer): TAVRational;
begin
  Result.num := ANum;
  Result.den := ADen;
end;

function av_cmp_q(const AA, AB: TAVRational): Integer;
var
  LTmp: Int64;
begin
  // Mirrors libavutil/rational.c av_cmp_q including its handling of
  // the "undefined" cases (den 0 / num 0).
  LTmp := Int64(AA.num) * Int64(AB.den) - Int64(AB.num) * Int64(AA.den);
  if LTmp <> 0 then
  begin
    if ((LTmp xor Int64(AA.den) xor Int64(AB.den)) and Int64($8000000000000000)) <> 0 then
      Result := -1
    else
      Result := 1;
  end
  else if (AB.den <> 0) and (AA.den <> 0) then
    Result := 0
  else if (AA.num <> 0) and (AB.num <> 0) then
  begin
    if ((Int64(AA.num) xor Int64(AB.num)) and Int64($8000000000000000)) <> 0 then
      Result := -1
    else
      Result := 1;
  end
  else
    Result := Low(Integer); // INT_MIN, exactly like the C implementation
end;

function avio_tell(AStream: PAVIOContext): Int64;
const
  SEEK_REL = 1; // Byte based, relative seek: identical to C SEEK_CUR.
begin
  if Assigned(avio_seek) then
    Result := avio_seek(AStream, 0, SEEK_REL)
  else
    Result := 0;
end;

function av_err2str(ACode: Integer): string;
var
  LBuf: array[0..255] of AnsiChar;
  LLen: Integer;
  LText: AnsiString;
begin
  FillChar(LBuf, SizeOf(LBuf), 0);
  if Assigned(av_strerror) then
  begin
    LLen := av_strerror(ACode, @LBuf[0], SizeOf(LBuf) - 1);
    if (LLen < 0) or (LBuf[0] = #0) then
      LBuf[0] := #0;
  end;
  if LBuf[0] = #0 then
  begin
    // Copy the fallback text with an explicit length check: StrPCopy is
    // deprecated in Delphi 13 and would also overrun the fixed buffer.
    LText := AnsiString(Format('error %d', [ACode]));
    LLen := Length(LText);
    if LLen > High(LBuf) then
      LLen := High(LBuf);
    if LLen > 0 then
      Move(PAnsiChar(LText)^, LBuf[0], LLen);
    LBuf[LLen] := #0;
  end;
  Result := string(AnsiString(PAnsiChar(@LBuf[0])));
end;

function av_frame_data_ptr(const AFrame: PAVFrame): PPByte;
begin
  if AFrame = nil then
      Result := nil
  else
      Result := PPByte(@AFrame^.data[0]);
end;

function av_frame_line_ptr(const AFrame: PAVFrame): PInteger;
begin
  if AFrame = nil then
      Result := nil
  else
      Result := PInteger(@AFrame^.linesize[0]);
end;

function av_ptr_array_get(ABase: Pointer; AIndex: Integer): Pointer;
begin
  // ABase points at element 0 of an array of pointers; each element is one
  // machine pointer wide. Negative indexes are rejected instead of reading
  // before the array.
  Result := nil;
  if (ABase = nil) or (AIndex < 0) then
    Exit;
  Result := PPointer(PByte(ABase) + NativeUInt(AIndex) * SizeOf(Pointer))^;
end;

function av_stream_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVStream;
begin
  Result := nil;
  if AFmt = nil then
    Exit;
  Result := PAVStream(av_ptr_array_get(AFmt^.streams, AIndex));
end;

function av_chapter_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVChapter;
begin
  Result := nil;
  if AFmt = nil then
    Exit;
  Result := PAVChapter(av_ptr_array_get(AFmt^.chapters, AIndex));
end;

function av_program_get(const AFmt: PAVFormatContext; AIndex: Integer): PAVProgram;
begin
  Result := nil;
  if AFmt = nil then
    Exit;
  Result := PAVProgram(av_ptr_array_get(AFmt^.programs, AIndex));
end;

initialization
  FFmpeg_Missing_Functions := TStringList.Create;
  FFmpeg_Load_Log := TStringList.Create;
  { Probe the platform search path so a demo that simply drops the DLLs beside
    its executable needs no call of its own. Kept silent: a program that calls
    Load_ffmpeg with a directory afterwards must not inherit these failures. }
  FFmpeg_Quiet_Load := True;
  try
      Load_ffmpeg();
  finally
      FFmpeg_Quiet_Load := False;
  end;
finalization
  Free_ffmpeg;
  FreeAndNil(FFmpeg_Missing_Functions);
  FreeAndNil(FFmpeg_Load_Log);

end.


