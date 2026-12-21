{ ==============================================================================
  Z.FFMPEG.Loader.inc  -  run time binding of the FFmpeg 9.0.2 shared libraries.
  This include is placed inside the implementation section of Z.FFMPEG.pas.
  Behaviour:
    * Every library is opened independently, so a partially deployed FFmpeg
      installation still yields a usable binding.
    * Libraries are opened in dependency order (avutil first, avfilter and
      avdevice last). On Windows the dependent DLLs are resolved by base name,
      which only works when the provider is already inside the process, hence
      the fixed order.
    * Every entry point is stored in the typed variables declared by the
      Z.FFMPEG.Api.*.inc files. A symbol that the loaded build does not export
      leaves the variable nil and is recorded in FFmpeg_Missing_Functions, so
      FFMPEGOK() still tells the truth about the mandatory API.
    * The registry built here also lets Free_ffmpeg reset every variable and
      lets FFmpeg_Function_Available answer by symbol name.
  ============================================================================== }
type
  { One resolved (or attempted) entry point. }
  TFFmpegBindingEntry = record
    Name: PAnsiChar;      // C symbol name, owned by the constant table
    Slot: PPointer;       // address of the Pascal variable holding the address
    Lib : TFFmpegLibrary; // providing library
  end;

{ POSIX dynamic loading for Delphi targets.

  FPC resolves libraries through the Dynlibs unit on every platform, but
  Delphi only gives LoadLibrary/GetProcAddress on Windows. Without these
  declarations the whole binding refuses to compile for Android, which is one
  of the platforms the tools are deployed to. The names differ per system:
  bionic (Android) exposes them in libdl.so, Linux in libdl.so.2, macOS in
  the system library. }
{$IFNDEF MSWINDOWS}
{$IFNDEF FPC}
const
  C_RTLD_LAZY = 1;
{$IFDEF ANDROID}
function dlopen(const AFileName: PAnsiChar; AFlags: Integer): Pointer; cdecl; external 'libdl.so' name 'dlopen';
function dlsym(AHandle: Pointer; const AName: PAnsiChar): Pointer; cdecl; external 'libdl.so' name 'dlsym';
function dlclose(AHandle: Pointer): Integer; cdecl; external 'libdl.so' name 'dlclose';
{$ELSE}
  // Delphi defines MACOS/MACOS64 for macOS targets, FPC defines DARWIN only,
  // so both spellings have to be accepted or one toolchain silently falls back
  // to the ELF branch and looks for libdl.so.2 on a Mac.
  {$IF DEFINED(MACOS) OR DEFINED(DARWIN)}
function dlopen(const AFileName: PAnsiChar; AFlags: Integer): Pointer; cdecl; external '/usr/lib/libSystem.B.dylib' name 'dlopen';
function dlsym(AHandle: Pointer; const AName: PAnsiChar): Pointer; cdecl; external '/usr/lib/libSystem.B.dylib' name 'dlsym';
function dlclose(AHandle: Pointer): Integer; cdecl; external '/usr/lib/libSystem.B.dylib' name 'dlclose';
  {$ELSE}
function dlopen(const AFileName: PAnsiChar; AFlags: Integer): Pointer; cdecl; external 'libdl.so.2' name 'dlopen';
function dlsym(AHandle: Pointer; const AName: PAnsiChar): Pointer; cdecl; external 'libdl.so.2' name 'dlsym';
function dlclose(AHandle: Pointer): Integer; cdecl; external 'libdl.so.2' name 'dlclose';
  {$IFEND}
{$ENDIF}
{$ENDIF}
{$ENDIF}
{ OS error of the last failed library open.
  Delphi 13 does not expose GetLastOSError in System.SysUtils; Winapi.Windows
  provides GetLastError instead. FPC keeps GetLastOSError on every platform. }
function FFmpeg_Last_OS_Error: Integer;
begin
{$IFDEF FPC}
  Result := GetLastOSError;
{$ELSE}
  {$IFDEF MSWINDOWS}
  Result := GetLastError;
  {$ELSE}
  // POSIX has no per-thread "last error" for dlopen: the diagnostic text is
  // only available through dlerror(), which is stateful and must be consumed
  // by the caller. Reporting 0 keeps the log honest instead of printing a
  // stale errno value left over from an unrelated call.
  Result := 0;
  {$ENDIF}
{$ENDIF}
end;
var
  { OS handles of the opened libraries. }
  FFmpeg_Lib_Handles: array[TFFmpegLibrary] of TFFmpegLibHandle;
const
  { Open order. A library must appear after every library it imports:
    avutil <- swresample <- swscale <- avcodec <- avformat <- avfilter/avdevice. }
  FFmpeg_Load_Order: array[0..6] of TFFmpegLibrary = (
    flAvUtil, flSwResample, flSwScale, flAvCodec, flAvFormat, flAvFilter, flAvDevice);
var
  { Flat registry of every entry point the unit knows about. }
  FFmpeg_Bindings: array of TFFmpegBindingEntry;
  FFmpeg_Bind_Count: Integer = 0;
  FFmpeg_Bind_Capacity: Integer = 0;
  { Number of symbols that could not be resolved during the last load. }
  FFmpeg_Missing_Count: Integer = 0;
{ ------------------------------------------------------------------ helpers }
function LibOpenFile(const AFileName: string): TFFmpegLibHandle;
begin
  Result := 0;
  if AFileName = '' then
    Exit;
{$IFDEF FPC}
  Result := LoadLibrary(AnsiString(AFileName));
{$ELSE}
  {$IFDEF MSWINDOWS}
  Result := TFFmpegLibHandle(LoadLibrary(PChar(AFileName)));
  {$ELSE}
  // A non Windows Delphi build has no LoadLibrary at all; see the declarations
  // at the top of this include. RTLD_LAZY resolves symbols on first call,
  // which is what the per-symbol binding below expects.
  Result := TFFmpegLibHandle(dlopen(PAnsiChar(AnsiString(AFileName)), C_RTLD_LAZY));
  {$ENDIF}
{$ENDIF}
end;
procedure LibCloseHandle(AHandle: TFFmpegLibHandle);
begin
  if AHandle = 0 then
    Exit;
{$IFDEF FPC}
  UnloadLibrary(AHandle);
{$ELSE}
  {$IFDEF MSWINDOWS}
  FreeLibrary(HMODULE(AHandle));
  {$ELSE}
  dlclose(Pointer(AHandle));
  {$ENDIF}
{$ENDIF}
end;
function LibSymbol(AHandle: TFFmpegLibHandle; const AName: PAnsiChar): Pointer;
begin
  Result := nil;
  if (AHandle = 0) or (AName = nil) then
    Exit;
{$IFDEF FPC}
  Result := GetProcedureAddress(AHandle, AnsiString(AName));
{$ELSE}
  {$IFDEF MSWINDOWS}
  Result := GetProcAddress(HMODULE(AHandle), AName);
  {$ELSE}
  Result := dlsym(Pointer(AHandle), AName);
  {$ENDIF}
{$ENDIF}
end;
function Missing_Has(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to FFmpeg_Missing_Functions.Count - 1 do
    if CompareText(FFmpeg_Missing_Functions[I], AText) = 0 then
      Exit(True);
end;
procedure MissingAdd(const AName: PAnsiChar; ALib: TFFmpegLibrary);
var
  LText: string;
begin
  if FFmpeg_Missing_Functions = nil then
    Exit;
  Inc(FFmpeg_Missing_Count);
  LText := string(AnsiString(AName));
  // Never use TStringList.IndexOf here. It routes through AnsiCompareText,
  // which on Windows LCL programs runs lazutf8.UTF8CompareText and calls
  // RaiseLastOSError when the locale compare fails. The first pass of BindAll
  // happens in unit initialization - before the LCL locale support exists - so
  // a machine that lacks the DLLs raised EOSError 6 ("invalid handle") from
  // inside our own initialization and the process died with exit code 217
  // before a window could appear. Entry point names are plain ASCII, so a
  // byte-wise CompareText is both correct and free of OS side effects.
  if not Missing_Has(LText) then
    FFmpeg_Missing_Functions.Add(LText);
end;
{ Registers one variable in the flat registry and resolves it.
  AVar is an untyped "var" parameter on purpose: address-of on a procedural
  variable is not portable between compilers, while an untyped var parameter
  always receives the true address of the storage. }
procedure Bind(var AVar; const AName: PAnsiChar; ALib: TFFmpegLibrary);
var
  LSlot: PPointer;
begin
  LSlot := PPointer(@AVar);
  if FFmpeg_Bind_Count >= FFmpeg_Bind_Capacity then
  begin
    FFmpeg_Bind_Capacity := 256 + FFmpeg_Bind_Capacity * 2;
    SetLength(FFmpeg_Bindings, FFmpeg_Bind_Capacity);
  end;
  FFmpeg_Bindings[FFmpeg_Bind_Count].Name := AName;
  FFmpeg_Bindings[FFmpeg_Bind_Count].Slot := LSlot;
  FFmpeg_Bindings[FFmpeg_Bind_Count].Lib  := ALib;
  Inc(FFmpeg_Bind_Count);
  LSlot^ := LibSymbol(FFmpeg_Lib_Handles[ALib], AName);
  if LSlot^ = nil then
    MissingAdd(AName, ALib);
end;
{ Clears every entry point variable and empties the registry. }
procedure BindReset;
var
  I: Integer;
begin
  for I := 0 to FFmpeg_Bind_Count - 1 do
    if FFmpeg_Bindings[I].Slot <> nil then
      FFmpeg_Bindings[I].Slot^ := nil;
  FFmpeg_Bind_Count := 0;
  if FFmpeg_Missing_Functions <> nil then
    FFmpeg_Missing_Functions.Clear;
  FFmpeg_Missing_Count := 0;
end;
{ Resolves every entry point listed in the generated binding table. }
procedure BindAll;
begin
  {$I Z.FFMPEG.Bind.inc}
end;
{ ------------------------------------------------------------ public helpers }
{ Full file name of one library.

  Windows FFmpeg shared builds always carry the major version (avutil-61.dll).
  Android packages do not: the APK ships libavutil.so, libavcodec.so and
  friends, and the loader must ask for exactly that name. Linux distributions
  use either form, so Load_ffmpeg retries with the unversioned name there. }
function FFmpegLibraryFileName(ALib: TFFmpegLibrary): string;
var
  LBase: string;
begin
  LBase := FFmpegLibraryBaseName[ALib];
{$IFDEF MSWINDOWS}
  // Windows shared builds use name-major.dll, e.g. avutil-61.dll.
  Result := Format('%s-%d.dll', [LBase, FFmpegLibraryMajor[ALib]]);
{$ELSE}
  {$IF DEFINED(DARWIN) OR DEFINED(MACOS)}
  // macOS: libavutil.61.dylib
  Result := Format('lib%s.%d.dylib', [LBase, FFmpegLibraryMajor[ALib]]);
  {$ELSE}
  {$IFDEF ANDROID}
  // Android: the APK carries libavutil.so without a version suffix.
  Result := Format('lib%s.so', [LBase]);
  {$ELSE}
  // Linux and other ELF systems: libavutil.so.61
  Result := Format('lib%s.so.%d', [LBase, FFmpegLibraryMajor[ALib]]);
  {$ENDIF}
  {$IFEND}
{$ENDIF}
end;

{ Alternative name to try when the primary one is missing, or '' when there
  is nothing to fall back to. Only ELF systems need it: Windows and macOS
  builds always carry the version. }
function FFmpegLibraryAlternateFileName(ALib: TFFmpegLibrary): string;
{$IFDEF MSWINDOWS}
begin
  Result := '';
end;
{$ELSE}
{$IF DEFINED(DARWIN) OR DEFINED(MACOS)}
begin
  Result := '';
end;
{$ELSE}
{$IFDEF ANDROID}
begin
  Result := '';
end;
{$ELSE}
begin
  Result := Format('lib%s.so', [FFmpegLibraryBaseName[ALib]]);
end;
{$ENDIF}
{$IFEND}
{$ENDIF}
{ The same library at another major version.

  The binding is generated against one FFmpeg release (the majors above), but a
  distribution ships whatever it ships - Debian 13 carries avcodec 61, FreeBSD
  15 carries 62, and neither has the unversioned symlink unless the -dev
  package is installed. Refusing to open those builds made the loader look
  broken on a machine where FFmpeg was installed and working.

  The fallback only walks *down* from the built-in major: a newer library than
  the binding was generated for may have grown fields the records here do not
  know about, which is corruption rather than compatibility. Older majors
  mostly just removed deprecated entry points, and every removed entry point
  lands in FFmpeg_Missing_Functions where it can be seen. }
function FFmpegLibraryMajorFileName(ALib: TFFmpegLibrary; AMajor: Integer): string;
var
  LBase: string;
begin
  LBase := FFmpegLibraryBaseName[ALib];
{$IFDEF MSWINDOWS}
  Result := Format('%s-%d.dll', [LBase, AMajor]);
{$ELSE}
  {$IF DEFINED(DARWIN) OR DEFINED(MACOS)}
  Result := Format('lib%s.%d.dylib', [LBase, AMajor]);
  {$ELSE}
  {$IFDEF ANDROID}
  Result := '';
  {$ELSE}
  Result := Format('lib%s.so.%d', [LBase, AMajor]);
  {$ENDIF}
  {$IFEND}
{$ENDIF}
end;

{ How far down the fallback walks before it gives up: eight majors is about
  three years of FFmpeg releases, and anything older is not worth binding. }
const
  FFmpeg_Major_Fallback_Depth = 8;

var
  { Major the libraries were actually opened at, per library. Zero = missing. }
  FFmpeg_Loaded_Major: array[TFFmpegLibrary] of Integer;
  { File name each library was actually opened from, for the log and for tools
    that need to say which build they are really running on. }
  FFmpeg_Loaded_File: array[TFFmpegLibrary] of string;
function FFmpeg_Major_Of(ALib: TFFmpegLibrary): Integer;
begin
  Result := FFmpeg_Loaded_Major[ALib];
end;
function FFmpeg_File_Of(ALib: TFFmpegLibrary): string;
begin
  Result := FFmpeg_Loaded_File[ALib];
end;
function FFmpeg_Function_Available(const AName: string): Boolean;
var
  I: Integer;
  LName: AnsiString;
begin
  Result := False;
  if (AName = '') or (FFmpeg_Bind_Count = 0) then
    Exit;
  LName := AnsiString(AName);
  for I := 0 to FFmpeg_Bind_Count - 1 do
    if (FFmpeg_Bindings[I].Name <> nil) and
       (AnsiString(FFmpeg_Bindings[I].Name) = LName) then
    begin
      Result := FFmpeg_Bindings[I].Slot^ <> nil;
      Exit;
    end;
end;
function Load_ffmpeg(ALibraryPath: string): Boolean;
var
  LLib: TFFmpegLibrary;
  LIdx, LMaj, LMajUsed: Integer;
  LFile: string;
  LAlt: string;
  LDir: string;
begin
  Free_ffmpeg;
  { The log describes this attempt only: a previous probe's failures must not
    survive into it, otherwise a successful load still prints a wall of
    "failed ... (os error 126)" lines that belong to an unrelated attempt. }
  if (FFmpeg_Load_Log <> nil) and (not FFmpeg_Quiet_Load) then
      FFmpeg_Load_Log.Clear;
  if ALibraryPath <> '' then
    LDir := IncludeTrailingPathDelimiter(ALibraryPath)
  else
    LDir := '';
  FFmpeg_Library_Path := LDir;
  FFmpeg_Major_Drift := False;
  for LLib := Low(TFFmpegLibrary) to High(TFFmpegLibrary) do
    begin
      FFmpeg_Loaded_Major[LLib] := 0;
      FFmpeg_Loaded_File[LLib] := '';
    end;
  // Load in dependency order: every provider must already be inside the
  // process before a dependent DLL is opened, otherwise Windows reports
  // ERROR_MOD_NOT_FOUND (126).
  for LIdx := Low(FFmpeg_Load_Order) to High(FFmpeg_Load_Order) do
  begin
    LLib := FFmpeg_Load_Order[LIdx];
    LMajUsed := FFmpegLibraryMajor[LLib];
    LFile := LDir + FFmpegLibraryFileName(LLib);
    FFmpeg_Lib_Handles[LLib] := LibOpenFile(LFile);
    // ELF systems may ship either libavutil.so.61 or plain libavutil.so.
    // Retry once with the alternative spelling before giving up on the library.
    if FFmpeg_Lib_Handles[LLib] = 0 then
    begin
      LAlt := LDir + FFmpegLibraryAlternateFileName(LLib);
      if LAlt <> '' then
      begin
        FFmpeg_Lib_Handles[LLib] := LibOpenFile(LAlt);
        if FFmpeg_Lib_Handles[LLib] <> 0 then
          begin
            LFile := LAlt;
            { An unversioned symlink says nothing about the major behind it, so
              the honest report is zero (unknown) rather than the built-in
              major. FreeBSD's /usr/local/lib/libavcodec.so points at 62 today
              and at whatever the next package ships tomorrow. }
            LMajUsed := 0;
          end;
      end;
    end;
    // Then walk down through the older majors. A distribution that ships
    // avcodec 61 has no .so.63 and no unversioned symlink, and is otherwise a
    // perfectly usable provider.
    if FFmpeg_Lib_Handles[LLib] = 0 then
      for LMaj := FFmpegLibraryMajor[LLib] - 1 downto
        FFmpegLibraryMajor[LLib] - FFmpeg_Major_Fallback_Depth do
        begin
          if LMaj <= 0 then
              Break;
          LAlt := LDir + FFmpegLibraryMajorFileName(LLib, LMaj);
          if LAlt = '' then
              Break;
          FFmpeg_Lib_Handles[LLib] := LibOpenFile(LAlt);
          if FFmpeg_Lib_Handles[LLib] <> 0 then
            begin
              LFile := LAlt;
              LMajUsed := LMaj;
              Break;
            end;
        end;
    if FFmpeg_Lib_Handles[LLib] <> 0 then
      begin
        FFmpeg_Loaded_File[LLib] := LFile;
        FFmpeg_Loaded_Major[LLib] := LMajUsed;
        if LMajUsed <> FFmpegLibraryMajor[LLib] then
            FFmpeg_Major_Drift := True;
      end;
    if (FFmpeg_Load_Log <> nil) and (not FFmpeg_Quiet_Load) then
    begin
      if FFmpeg_Lib_Handles[LLib] <> 0 then
        FFmpeg_Load_Log.Add('loaded ' + LFile)
      else
        FFmpeg_Load_Log.Add(Format('failed %s (os error %d)', [LFile, FFmpeg_Last_OS_Error]));
    end;
  end;
  BindAll;
  FFmpeg_Loaded := (FFmpeg_Lib_Handles[flAvUtil] <> 0) and
                   (FFmpeg_Lib_Handles[flAvCodec] <> 0) and
                   (FFmpeg_Lib_Handles[flAvFormat] <> 0);
  Result := FFmpeg_Loaded;
end;
function Load_ffmpeg: Boolean;
begin
  Result := Load_ffmpeg('');
end;
procedure Free_ffmpeg;
var
  LLib: TFFmpegLibrary;
  LIdx: Integer;
begin
  BindReset;
  for LIdx := High(FFmpeg_Load_Order) downto Low(FFmpeg_Load_Order) do
  begin
    LLib := FFmpeg_Load_Order[LIdx];
{$IFDEF POSIX}
    { Do NOT dlclose here. Player units run their decode/convert work on
      worker threads, and those threads are finalised after this unit's
      finalization. Unmapping libav*.so underneath a thread that is still
      inside an av_* call produces a SIGSEGV at process exit - measured on
      Linux/x86_64 with Player1 and Player2, while the single threaded reader
      never crashed. Dropping the handle is enough: the mapping lives until
      the process exits, which is where the OS reclaims it anyway. }
    FFmpeg_Lib_Handles[LLib] := 0;
{$ELSE}
    LibCloseHandle(FFmpeg_Lib_Handles[LLib]);
    FFmpeg_Lib_Handles[LLib] := 0;
{$ENDIF}
  end;
  FFmpeg_Loaded := False;
end;
function FFMPEGOK: Boolean;
begin
  // Only the entry points the wrapper units cannot work without. The lookup
  // goes through the registry so it does not depend on how the compiler
  // treats a procedural variable in an Assigned() call.
  Result := FFmpeg_Loaded and
            FFmpeg_Function_Available('avcodec_alloc_context3') and
            FFmpeg_Function_Available('avformat_open_input') and
            FFmpeg_Function_Available('av_read_frame') and
            FFmpeg_Function_Available('av_frame_alloc') and
            FFmpeg_Function_Available('av_packet_alloc');
end;

