unit _907_LivePullGLForm;

{
  907  live pull, presented by the ZEngine OpenGL control
  ======================================================

  Same wire, same receiver as 906 (X:\ffmpeg\Z.FFMPEG.Reader.pas).  The single
  difference is the last centimetre: 906 blits the decoded frame into a TPaintBox
  with GDI, this demo hands the frame to TDrawEngine_OpenGL
  (X:\Render\LCL_Opengl\Z.DrawEngine.LCL.OpenGL.pas) as a texture, and every
  number on the window is drawn by the same engine, inside the same GL canvas,
  next to the video.

  WHY
  ---
  906 measured itself and found three ceilings, none of them the network and none
  of them the decoder: a 15 fps repaint gate in the demo, a 10.7 ms HALFTONE
  StretchBlt, and a TTimer that really fires 32 times a second.  Removing those
  reached 25 fps at 720p, but the picture still crosses the CPU twice per frame
  (decode -> raster -> DIB -> GDI blit).  Here the raster becomes a GL texture and
  the scaling happens in the rasterizer, so the CPU resample and the GDI blit are
  simply not in the frame budget any more.

  Whether that is faster depends on the machine, and the window says which machine
  it is talking to: the GL renderer string and the texture size limit are on the
  panel, and flush/swap are measured separately from the draw.  With a vendor ICD
  the GL path is the cheap one; on a host that only has Microsoft's software
  rasterizer it is the expensive one.  Both are real answers and the demo reports
  the one it found instead of assuming.

  THREADING
  ---------
  The worker owns the reader.  It decodes into a private raster and copies the
  finished frame into FRaster under FRasterLock.  The GUI copies FRaster into
  FPresent in Request_Paint and only ever draws FPresent: the GL backend uploads
  textures during Flush, which happens after the render handler returns, so the
  raster it reads must be one the worker cannot touch.  That copy is the price of
  not holding a lock across a GL upload, and its cost is on the panel.

  COMMAND LINE (all optional, all relative to the exe folder)
  ----------------------------------------------------------
    -auto:<seconds>   run unattended for N seconds, write <exe>_frame.png (the GL
                      buffer read back) and <exe>_run.log, then exit 0.
    -url:<address>    override the stream address.
    -udp              receive RTSP over UDP.
    -nogpu            decode in software.
}

{$MODE DELPHI}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, ExtCtrls, Math, Windows,
  GL,
  Z.Core, Z.PascalStrings, Z.Status, Z.MemoryRaster, Z.Geometry2D, Z.DrawEngine,
  Z.DrawEngine.LCL.OpenGL,
  Z.FFMPEG, Z.FFMPEG.Reader;

type
  { What the worker publishes for the window; copied, never shared. }
  TPullView = record
    Running: Boolean;
    State: string;
    Codec: string;
    Size_Text: string;
    Stream_FPS: Integer;
    Real_FPS: Double;
    Frames: Int64;
    Gap_Max_MS: Double;
    Reconnects: Integer;
    Last_Error: string;
  end;

  TLivePullGLForm = class(TForm)
    glView: TDrawEngine_OpenGL;
    tmrUi: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure tmrUiTimer(Sender: TObject);
    procedure glViewRender(Sender: TObject);
    procedure AppException(Sender: TObject; E: Exception);
    procedure Status_Hook(Text_: SystemString; const ID: Integer);
  private
    { The frame the worker publishes, and the copy the GL backend is allowed to
      read.  Two rasters, not one: see the threading note above. }
    FRaster: TMRaster;
    FRasterLock: TCritical;
    FPresent: TMRaster;
    FView: TPullView;
    FSnapLock: TCritical;
    { The log lives here, behind a lock, because the worker thread writes it. }
    FLog: TStringList;
    FLogLock: TCritical;
    FDrained: Integer;
    FRun_Request: Boolean;
    FWorker_Busy: Boolean;
    FUrl: string;
    FTcp: Boolean;
    FGpu: Boolean;
    FReconnect: Boolean;
    FAuto_Seconds: Integer;
    { Percentage of the fitted video size that is actually presented.  Not a
      convenience knob: on a software rasterizer the fill of the destination
      rectangle is the whole frame budget, so the scaling law is the proof that
      the cost is destination pixels and not the decode. }
    FScale_Pct: Integer;
    { Skips every piece of overlay text.  Diagnostic only: it separates the cost
      of the video quad from the cost of the glyph quads, which on a software
      rasterizer are two very different bills. }
    FNo_Info: Boolean;
    FAuto_Start: TTimeTick;
    FAuto_Done: Boolean;
    FFiles_Done: Boolean;
    { FFrame_Seq is bumped by the worker for every decoded picture, FGUI_Seq by
      the GUI for every picture it copied into FPresent.  Comparing them is what
      makes the presenter follow the stream instead of a timer: a 64 bit field
      written under a lock and read without one is safe here on x64, and a read
      that is one frame stale only costs one redundant copy. }
    FFrame_Seq: Int64;
    FGUI_Seq: Int64;
    { Set as soon as the window starts closing: the worker asks for repaints by
      handle and that must stop before the handle goes away. }
    FClosing: Boolean;
    { 1 while a repaint request is already in flight - the worker asks once per
      decoded frame and a slow paint must drop frames, not queue them. }
    FRepaint_Pending: Integer;
    { When the presenter last painted.  Frames drive the paint while a stream is
      up, but the panel has to appear, and keep showing "connecting"/"open
      failed", while nothing arrives at all; the idle path in the timer keeps it
      alive at a rate that costs nothing next to a video quad. }
    FLast_Paint_Tick: TTimeTick;
    { Width of the caption column, measured from the longest caption on the first
      frame.  A constant was wrong: at 18 px "present size" is about 112 px wide
      and the old 98 px column let the caption run into the value. }
    FValue_X: Integer;
    { Set when the demo cannot pull at all (missing DLLs).  Shown in the panel and
      in the centre of the video area instead of an unexplained black window. }
    FLoad_Error: string;
    { Presentation accounting for the once-a-second panel/log line. }
    FPresent_Count: Integer;
    FPresent_Window: TTimeTick;
    FPresent_FPS: Double;
    FCopy_MS: Double;
    FCopy_MS_Sum: Double;
    FFlush_MS: Double;
    FFlush_MS_Sum: Double;
    FSwap_MS: Double;
    FSwap_MS_Sum: Double;
    FRender_MS: Double;
    FRender_MS_Sum: Double;
    FDraw_Count: Integer;
    { Backend draw calls submitted by the last frame.  A glyph is one quad, so
      this number says whether a frame is dominated by the picture or by text. }
    FDraw_Calls_Last: Int64;
    FDraw_Calls_Per_Frame: Double;
    { What this machine's GL actually is.  Filled on the first render, when the
      context is current, and shown on the panel because it decides whether the
      whole idea can be fast here. }
    FGL_Info_Done: Boolean;
    FGL_Renderer: string;
    FGL_Vendor: string;
    FMax_Tex: Integer;
    FStart_Tick: TTimeTick;
    FExit_Code: Integer;
    { Palette.  Fields rather than typed constants so a colour change is one line
      and DEColor() keeps its own semantics. }
    FCol_BG, FCol_Panel, FCol_Edge, FCol_Head, FCol_Cap, FCol_Text,
      FCol_Good, FCol_Warn, FCol_Bad, FCol_Dim: TDEColor;
    function Artifact(const Suffix: string): string;
    procedure Log_Line(const S: string);
    procedure Flush_Log;
    procedure Publish(const V: TPullView);
    function Snapshot: TPullView;
    procedure Start_Play;
    procedure Stop_Play;
    procedure Run_Worker;
    procedure Read_Command_Line;
    procedure Request_Paint(Data: PtrInt);
    procedure Render_Scene;
    procedure Panel_Row(var Y: Integer; const Cap, Value_: string;
      Value_Color: TDEColor);
    procedure Read_GL_Info;
    function Load_ffmpeg_Guarded: Boolean;
    function Fit_Text(const S: string; Size, Max_W: Integer): string;
    function Save_GL_Frame(const FileName: string): Boolean;
    procedure Write_Evidence;
    procedure Auto_Tick;
  public
    property Exit_Code: Integer read FExit_Code;
  end;

var
  LivePullGLForm: TLivePullGLForm;
implementation

{$R *.lfm}


const
  { How long the GUI waits for a worker that was asked to stop.  The reader's
    own socket timeout is six seconds, so ten leaves room for one parked read
    plus the reopen attempt around it. }
  C_Worker_Grace_MS = 10000;
  { Layout, in screen pixels.  The GL backend keeps 1 unit = 1 pixel, so these
    are the same numbers the window uses. }
  C_Pad = 16;
  C_Row = 26;
  C_Text = 18;
  C_Small = 15;
  C_Hint_H = 28;
  C_Value_X = 98;      // caption column width inside the panel

{ ---------------------------------------------------------------- utilities }

{ Every file this program reads or writes lives in the exe folder and carries
  the exe name as its prefix, so the exe plus its DLLs is a complete install. }
function TLivePullGLForm.Artifact(const Suffix: string): string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0))) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + Suffix;
end;

procedure TLivePullGLForm.Log_Line(const S: string);
begin
  { The worker thread logs too, and neither LCL nor Win32 lets a background
    thread touch a control.  Everything goes into a locked list that the evidence
    writer and the panel read, which is also why a run's log survives the window. }
  FLogLock.Acquire;
  try
      FLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  finally
      FLogLock.Release;
  end;
end;

procedure TLivePullGLForm.Flush_Log;
begin
  { The window has no memo any more: the panel is drawn from Snapshot and the log
    is only a file.  The drain point stays because the status hook and the
    evidence writer both need one place that knows how much has arrived. }
  FLogLock.Acquire;
  try
      FDrained := FLog.Count;
  finally
      FLogLock.Release;
  end;
end;

procedure TLivePullGLForm.Status_Hook(Text_: SystemString; const ID: Integer);
begin
  Log_Line(Text_);
end;

procedure TLivePullGLForm.Publish(const V: TPullView);
begin
  FSnapLock.Acquire;
  try
      FView := V;
  finally
      FSnapLock.Release;
  end;
end;

function TLivePullGLForm.Snapshot: TPullView;
begin
  FSnapLock.Acquire;
  try
      Result := FView;
  finally
      FSnapLock.Release;
  end;
end;

{ ---------------------------------------------------------------- receiver UI }

procedure TLivePullGLForm.FormCreate(Sender: TObject);
begin
  FRaster := TMRaster.Create;
  FRasterLock := TCritical.Create('907.raster');
  FPresent := TMRaster.Create;
  FSnapLock := TCritical.Create('907.snap');
  FLog := TStringList.Create;
  FLogLock := TCritical.Create('907.log');
  FDrained := 0;
  FView.Running := False;
  FView.State := 'idle';
  FUrl := 'rtsp://127.0.0.1:8554/live/stream1';
  FTcp := True;
  FGpu := False;
  FReconnect := True;
  FAuto_Done := False;
  FFiles_Done := False;
  FScale_Pct := 100;
  FNo_Info := False;
  FExit_Code := 0;

  FCol_BG := DEColor(0.043, 0.055, 0.071, 1);
  FCol_Panel := DEColor(0.075, 0.086, 0.106, 1);
  FCol_Edge := DEColor(0.20, 0.24, 0.30, 1);
  FCol_Head := DEColor(0.50, 0.83, 0.63, 1);
  FCol_Cap := DEColor(0.45, 0.50, 0.58, 1);
  FCol_Text := DEColor(0.85, 0.89, 0.94, 1);
  FCol_Good := DEColor(0.50, 0.86, 0.64, 1);
  FCol_Warn := DEColor(0.93, 0.66, 0.26, 1);
  FCol_Bad := DEColor(0.94, 0.42, 0.38, 1);
  FCol_Dim := DEColor(0.38, 0.42, 0.48, 1);

  glView.ClearColor := FCol_BG;
  glView.AutoClear := True;
  { OnRender is public on the control, not published, so it cannot come from the
    .lfm; wiring it here keeps every visual decision in one place. }
  glView.OnRender := glViewRender;

  Read_Command_Line;

  if not Load_ffmpeg_Guarded then
    begin
      { Do not leave the user with an empty window and a log he will not read:
        the panel and the centre overlay both show this, and the idle repaint
        keeps the window honest instead of looking hung.  Pulling is skipped
        because the reader cannot be constructed without its DLLs. }
      if FLoad_Error = '' then
          FLoad_Error := 'ffmpeg DLLs are missing beside the exe';
      Log_Line('Load_ffmpeg failed: ' + FLoad_Error);
      FExit_Code := 2;
      AddDoStatusHookM(nil, Status_Hook);
      Application.OnException := AppException;
      tmrUi.Enabled := True;
      exit;
    end;
  { Library diagnostics go through the global status queue; this hook turns them
    into log lines.  The token is nil because a TForm is not a TCore_Object, and
    removal matches on the same value. }
  AddDoStatusHookM(nil, Status_Hook);
  Application.OnException := AppException;
  Log_Line('ffmpeg loaded');
  Log_Line('ready: ' + FUrl);
  tmrUi.Enabled := True;
  { Start pulling immediately.  Until now the only caller of Start_Play was
    Auto_Tick, which runs only when -auto:<sec> is on the command line, so a plain
    double-click opened a window that never opened the stream and never painted -
    the black rectangle the user saw.  -auto: now means "also exit after N
    seconds", not "and start at all". }
  Start_Play;
end;

{ Load_ffmpeg returns False when a DLL is absent, but on some builds it raises
  instead - the loader dereferences a nil entry point once the first module in the
  set is missing.  An exception here escapes FormCreate before Application.
  OnException is installed, and FPC then exits with code 217 and no window at all,
  which is indistinguishable from "nothing happened" when a user double-clicks a
  bare exe in an empty folder.  Converting it into a flag keeps the demo alive
  long enough to draw the reason. }
function TLivePullGLForm.Load_ffmpeg_Guarded: Boolean;
begin
  Result := False;
  try
      Result := Load_ffmpeg('');
  except
    on E: Exception do
      begin
        FLoad_Error := E.ClassName + ': ' + E.Message;
        Result := False;
      end;
  end;
end;

procedure TLivePullGLForm.AppException(Sender: TObject; E: Exception);
begin
  { Left to LCL the default handler opens a modal box, which in an unattended run
    can never be dismissed and is indistinguishable from a hang. }
  Log_Line('GUI exception: ' + E.ClassName + ': ' + E.Message);
  Write_Evidence;
  FExit_Code := 3;
  Application.Terminate;
end;

procedure TLivePullGLForm.FormDestroy(Sender: TObject);
var
  Deadline: TTimeTick;
begin
  FClosing := True;
  FRun_Request := False;
  { A worker still inside a read would free the reader under its own feet, so
    give it time to leave the loop - but not for ever. }
  Deadline := GetTimeTick + C_Worker_Grace_MS;
  while FWorker_Busy and (GetTimeTick < Deadline) do
      TCompute.Sleep(20);
  DeleteDoStatusHook(nil);
  DisposeObject(FRasterLock);
  DisposeObject(FSnapLock);
  DisposeObject(FLogLock);
  FreeAndNil(FLog);
  DisposeObject(FRaster);
  DisposeObject(FPresent);
end;

procedure TLivePullGLForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  { No more repaint requests from the worker once the window is on its way out. }
  FClosing := True;
  Write_Evidence;
end;

procedure TLivePullGLForm.Read_Command_Line;
var
  I: Integer;
  S: string;
begin
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      if SameText(Copy(S, 1, 6), '-auto:') then
          FAuto_Seconds := StrToIntDef(Copy(S, 7, Length(S)), 0)
      else if SameText(Copy(S, 1, 5), '-url:') then
          FUrl := Copy(S, 6, Length(S))
      else if SameText(S, '-udp') then
          FTcp := False
      else if SameText(S, '-nogpu') then
          FGpu := False
      else if SameText(Copy(S, 1, 7), '-scale:') then
          FScale_Pct := EnsureRange(StrToIntDef(Copy(S, 8, Length(S)), 100), 10, 100)
      else if SameText(S, '-noinfo') then
          FNo_Info := True;
    end;
end;

procedure TLivePullGLForm.Start_Play;
begin
  if FWorker_Busy then
      exit;
  if Trim(FUrl) = '' then
    begin
      Log_Line('no stream url');
      exit;
    end;
  FRun_Request := True;
  FWorker_Busy := True;
  Log_Line(Format('start pull: %s (%s, gpu %s, reconnect %s)',
    [FUrl, BoolToStr(FTcp, 'tcp', 'udp'), BoolToStr(FGpu, True), BoolToStr(FReconnect, True)]));
  TCompute.RunM_NP(Run_Worker);
end;

procedure TLivePullGLForm.Stop_Play;
begin
  FRun_Request := False;
end;

{ --------------------------------------------------------------- the worker }

{ One session per iteration of the outer loop: open, pull until the link fails
  or the user stops, close.  A failure is not an error to die on - it is the
  normal life of a live link - so the loop reopens with a backoff that doubles up
  to two seconds, which is what keeps a receiver attached to a camera that is
  rebooting instead of giving up on the first lost packet.
  This is 906's loop unchanged on purpose: the presentation is what this demo is
  about, and an untested change in the receiver would make every number below
  unattributable. }
procedure TLivePullGLForm.Run_Worker;
var
  Rd: TFFMPEG_Reader;
  Frame: TMRaster;
  V: TPullView;
  Backoff: Integer;
  T_Read: TTimeTick;
  Read_MS: Double;
  Now_Tick: TTimeTick;
  Gap_Start: TTimeTick;
  Window_Start: TTimeTick;
  Window_Frames: Integer;
  Opened: Boolean;
  Codec_Name: string;
  Prefix: TPascalString;
  Url_: TPascalString;
  Codec_Param: TPascalString;
begin
  V := Default(TPullView);
  Frame := TMRaster.Create;
  Backoff := 500;
  { Local variables are not zero filled in this mode, and a garbage gap start
    would be published as a one-off multi-second stall. }
  Gap_Start := 0;
  FStart_Tick := GetTimeTick;
  V.State := 'opening';
  V.Running := True;
  Publish(V);
  try
    while FRun_Request do
      begin
        Rd := nil;
        Opened := False;
        try
          try
            { Explicit TPascalString arguments: the five parameter overload is
              the only one that carries the RTSP transport flag, and a plain
              string literal for the last parameter leaves the compiler to pick
              between overloads that differ only by TPascalString conversion. }
            Prefix := '907> ';
            Url_ := FUrl;
            Codec_Param := '';
            Rd := TFFMPEG_Reader.Create(Prefix, Url_, FTcp, FGpu, Codec_Param);
            { The reader reports the real picture size only after the stream has
              been probed; zero means the open failed and the reason is already
              in the log hook. }
            Opened := (Rd.Width > 1) and (Rd.Height > 1);
            if not Opened then
              begin
                V.State := 'open failed';
                V.Last_Error := 'open failed: see log';
                Publish(V);
                Log_Line('open failed, will retry');
              end
            else
              begin
                if Assigned(Rd.VideoCodec) and (Rd.VideoCodec^.name <> nil) then
                    Codec_Name := string(Rd.VideoCodec^.name)
                else
                    Codec_Name := 'unknown';
                V.State := 'playing';
                V.Codec := Codec_Name;
                if Rd.GPU_Active then
                    V.Codec := V.Codec + ' / ' + Rd.GPU_Backend;
                V.Size_Text := Format('%dx%d', [Rd.Width, Rd.Height]);
                V.Stream_FPS := Rd.PSFRound;
                V.Last_Error := '';
                Publish(V);
                Log_Line(Format('playing: %s %dx%d %d fps (%s)', [Codec_Name,
                  Rd.Width, Rd.Height, Rd.PSFRound, Rd.GPU_Backend]));

                { The shared raster follows the stream size, not a constant: an
                  IP camera may deliver 1920x1080 while the test publisher uses
                  1280x720, and both have to look right. }
                FRasterLock.Acquire;
                try
                    FRaster.SetSize(Rd.Width, Rd.Height);
                finally
                    FRasterLock.Release;
                end;

                Window_Start := GetTimeTick;
                Window_Frames := 0;
                Backoff := 500;
                Gap_Start := 0;
                V.Gap_Max_MS := 0;
                while FRun_Request do
                  begin
                    T_Read := GetTimeTick;
                    if not Rd.ReadFrame(Frame, False) then
                      begin
                        { Both a live link that died and a local file that ran
                          out land here - the reader reports them the same way -
                          so the wording must not claim to know which one it was. }
                        V.Last_Error := 'read ended: link lost or end of file';
                        Log_Line(V.Last_Error);
                        break;
                      end;
                    Read_MS := GetTimeTick - T_Read;

                    FRasterLock.Acquire;
                    try
                        FRaster.Assign(Frame);
                        Inc(FFrame_Seq);
                    finally
                        FRasterLock.Release;
                    end;
                    { Ask for a repaint from the worker through LCL's own
                      thread-safe entry point.  The pending flag coalesces
                      requests, so a slow present drops pictures instead of
                      queueing them: a live view must show the newest frame. }
                    if InterlockedExchange(FRepaint_Pending, 1) = 0 then
                        Application.QueueAsyncCall(Request_Paint, 0);

                    Inc(V.Frames);
                    V.Running := True;
                    V.State := 'playing';
                    { The gap between two delivered pictures, not the time the
                      read call took: ReadFrame parks inside the demuxer until
                      the next picture arrives, so its duration is the frame
                      interval plus the decode.  What a viewer feels is the worst
                      gap in a window, which is how a stalling link shows up. }
                    Now_Tick := GetTimeTick;
                    if Gap_Start <> 0 then
                      begin
                        Read_MS := Now_Tick - Gap_Start;
                        if Read_MS > V.Gap_Max_MS then
                            V.Gap_Max_MS := Read_MS;
                      end;
                    Gap_Start := Now_Tick;
                    Inc(Window_Frames);
                    { The real frame rate is measured, never assumed: a link
                      that delivers 12 pictures per second still claims 25 in
                      its stream header, and that difference is the point of
                      showing both numbers. }
                    if Now_Tick - Window_Start >= 1000 then
                      begin
                        V.Real_FPS := Window_Frames * 1000 / (Now_Tick - Window_Start);
                        Window_Start := Now_Tick;
                        Window_Frames := 0;
                        Publish(V);
                        V.Gap_Max_MS := 0;
                      end;
                  end;
              end;
          except
            on E: Exception do
              begin
                V.Last_Error := E.ClassName + ': ' + E.Message;
                Log_Line('worker exception: ' + V.Last_Error);
              end;
          end;
        finally
            if Rd <> nil then
                DisposeObject(Rd);
          end;

        if not FRun_Request then
            break;

        if not FReconnect then
          begin
            V.State := 'stopped';
            V.Running := False;
            Publish(V);
            Log_Line('reconnect disabled, worker stops');
            break;
          end;

        Inc(V.Reconnects);
        V.State := 'reconnecting';
        V.Real_FPS := 0;
        Publish(V);
        Log_Line(Format('reconnect %d in %d ms', [V.Reconnects, Backoff]));
        { Sleep in slices so Stop is felt immediately even during a long backoff. }
        while (FRun_Request) and (Backoff > 0) do
          begin
            TCompute.Sleep(50);
            Dec(Backoff, 50);
          end;
        Backoff := Min(2000, Max(500, V.Reconnects * 500));
      end;

    V.Running := False;
    if V.State = 'playing' then
        V.State := 'closed';
    { The per-second rate is meaningless once the last session has stopped, so the
      final line reports the average over the whole run instead. }
    if (FStart_Tick <> 0) and (GetTimeTick > FStart_Tick) then
        V.Real_FPS := V.Frames * 1000 / (GetTimeTick - FStart_Tick);
    Publish(V);
    Log_Line(Format('worker finished: %d frames, %d reconnects, average %.1f fps',
      [V.Frames, V.Reconnects, V.Real_FPS]));
  finally
      DisposeObject(Frame);
      FRun_Request := False;
      FWorker_Busy := False;
    end;
end;

{ Runs on the GUI thread, queued by the worker.  Copies the newest decoded frame
  into the raster the GL backend is allowed to read, then asks the control for a
  paint.  The copy is measured because it is the only CPU pixel traffic left in
  this design, and a number that is claimed but not measured is not a design. }
procedure TLivePullGLForm.Request_Paint(Data: PtrInt);
var
  T0: TTimeTick;
  W, H: Integer;
begin
  InterlockedExchange(FRepaint_Pending, 0);
  if FClosing then
      exit;
  T0 := GetTimeTick;
  FRasterLock.Acquire;
  try
    W := FRaster.Width;
    H := FRaster.Height;
    if (W > 1) and (H > 1) and (FGUI_Seq <> FFrame_Seq) then
      begin
        if (FPresent.Width <> W) or (FPresent.Height <> H) then
            FPresent.SetSize(W, H);
        FPresent.Assign(FRaster);
        FGUI_Seq := FFrame_Seq;
        FCopy_MS_Sum := FCopy_MS_Sum + (GetTimeTick - T0);
        Inc(FDraw_Count);
      end;
  finally
      FRasterLock.Release;
  end;
  if glView <> nil then
    begin
      FLast_Paint_Tick := GetTimeTick;
      glView.InvalidateGL;
    end;
end;

{ --------------------------------------------------------------- the presenter }

{ The GL context is current here, so this is the one place where the renderer
  string can be asked for.  It is not decoration: TDETexture_OpenGL caps its
  upload tiles at 1024 and converts BGRA to RGBA on the CPU, so on a driver
  without an ICD the same code takes a completely different amount of time. }
{ DrawText does not clip.  A string that is wider than the rectangle it is
  given simply overruns it - measured on this build, a long RTSP address ran to
  the window edge and a driver message ran past it - so every variable-length
  line has to be shortened before it is drawn.  The width comes from the engine
  instead of a guessed characters-per-pixel, so truncation follows the real
  glyphs of the active font and stays correct when the font or the panel width
  changes. }
function TLivePullGLForm.Fit_Text(const S: string; Size, Max_W: Integer): string;
var
  i: Integer;
  Measured: TDEVec;
begin
  Result := S;
  if (S = '') or (Max_W <= 0) then
      Exit;
  { FPC cannot qualify a record-valued function result directly, and TDEVec is
    an array[0..1] of TGeoFloat (index 0 = x), not a record with fields. }
  Measured := glView.Engine.GetTextSize(Result, Size);
  if Measured[0] <= Max_W then
      Exit;
  { Drop one character at a time and keep the three dots, so the reader can see
    that something was removed instead of reading a silently cut address. }
  for i := Length(S) downto 1 do
    begin
      Result := Copy(S, 1, i) + '..';
      Measured := glView.Engine.GetTextSize(Result, Size);
      if Measured[0] <= Max_W then
          Exit;
    end;
  Result := '';
end;

procedure TLivePullGLForm.Read_GL_Info;
var
  P: PAnsiChar;
begin
  FGL_Info_Done := True;
  P := PAnsiChar(glGetString(GL_RENDERER));
  if P <> nil then
      FGL_Renderer := string(P)
  else
      FGL_Renderer := 'unknown';
  P := PAnsiChar(glGetString(GL_VENDOR));
  if P <> nil then
      FGL_Vendor := string(P)
  else
      FGL_Vendor := 'unknown';
  FMax_Tex := glView.GLInterface.MaxTexture;
  Log_Line(Format('gl: %s / %s, max texture %d', [FGL_Renderer, FGL_Vendor, FMax_Tex]));
end;

{ Called by the control for every paint: the framebuffer has been cleared, the
  engine is waiting for commands, and the control flushes and swaps when this
  returns.  Never call Flush here - the control owns that, and flushing twice
  submits every deferred tile upload twice. }
procedure TLivePullGLForm.glViewRender(Sender: TObject);
var
  T0: TTimeTick;
begin
  T0 := GetTimeTick;
  if not FGL_Info_Done then
      Read_GL_Info;
  { MaxTexture is only known once a picture tile has been sized, so it is picked
    up as soon as the backend reports it instead of staying at the zero we read
    during the first paint. }
  if (FMax_Tex <= 0) and (glView.GLInterface.MaxTexture > 0) then
      FMax_Tex := glView.GLInterface.MaxTexture;
  { GLStat_FlushMs / GLStat_SwapMs describe the frame that finished, i.e. the one
    the user just looked at, which is the only frame whose cost matters. }
  if FDraw_Count > 0 then
    begin
      FFlush_MS_Sum := FFlush_MS_Sum + GLStat_FlushMs;
      FSwap_MS_Sum := FSwap_MS_Sum + GLStat_SwapMs;
    end;
  Render_Scene;
  FDraw_Calls_Last := glView.GLInterface.DrawCallCount;
  Inc(FPresent_Count);
  FRender_MS_Sum := FRender_MS_Sum + (GetTimeTick - T0);
end;

{ ZEngine draws coloured runs inside a single string.  A pair of pipe characters
  delimits a Pascal expression list that TDrawTextExpressionRunTime evaluates with
  its style fields exposed as variables (COLOR, BK_COLOR, SIZE, ID, BOX_COLOR,
  BOX_Line); the operators registered for it are c/cr/color/setcolor/rgb/rgba,
  bgr/bgra, red/green/blue/alpha, r/g/b/a, size, line/boxline, box/boxcolor and
  the bk_* family.  TDrawEngine.DrawText parses that markup for every string it is
  given - the plain entry point calls Get_Cache_Segmention_Text - so a label, a
  value and a unit can carry three colours in one call and get measured as one
  run, which is exactly what the side panel needs.  "||" restores the colour that
  was passed to DrawText (an empty run, or one of default/nil/null/origin).
  The numbers are formatted and then the decimal separator is forced to '.', since
  the expression parser is locale blind and a comma would split the arguments. }
function Mark_Color(const S: string; const C: TDEColor): string;
var
  Args: string;
  Fmt: TFormatSettings;
begin
  { A TFormatSettings copy with a dot: the expression parser is locale blind, and
    rewriting the separators afterwards is exactly the mistake that made this
    string invalid - "%.3f" produced "0.930,0.660,..." and a blanket comma to dot
    replacement then turned the argument separators into dots as well, so the run
    failed to parse and the raw markup was drawn as text. }
  Fmt := DefaultFormatSettings;
  Fmt.DecimalSeparator := '.';
  Args := Format('%.3f,%.3f,%.3f,%.3f', [C[0], C[1], C[2], C[3]], Fmt);
  { A pipe inside the payload would be read as a delimiter and swallow the colour
    change; the panel never needs one, so it is dropped rather than escaped. }
  Result := '|color(' + Args + ')|' + StringReplace(S, '|', '/', [rfReplaceAll]) + '||';
end;

{ One row of the side panel: grey caption, coloured value.  The rect for the
  value starts after the caption column so long values cannot overlap the
  caption, and DrawText clips nothing - the column width is the guard. }
procedure TLivePullGLForm.Panel_Row(var Y: Integer; const Cap, Value_: string;
  Value_Color: TDEColor);
var
  W, X0: Integer;
begin
  W := glView.ClientWidth;
  X0 := W - Max(300, Min(400, W div 4));
  glView.Engine.DrawText(Cap, C_Text, RectV2(X0 + C_Pad, Y, X0 + C_Pad + FValue_X - 8, Y + C_Row),
    FCol_Cap, False);
  glView.Engine.DrawText(Value_, C_Text, RectV2(X0 + C_Pad + FValue_X, Y, W - C_Pad, Y + C_Row),
    Value_Color, False);
  Inc(Y, C_Row);
end;

procedure TLivePullGLForm.Render_Scene;
var
  W, H, Panel_W, X0, VX, VY, VW, VH, Y: Integer;
  SW, SH, DW, DH, DX, DY: Integer;
  Scale: Double;
  V: TPullView;
  State_Color: TDEColor;
begin
  W := glView.ClientWidth;
  H := glView.ClientHeight;
  if (W < 200) or (H < 120) then
      exit;
  glView.Engine.FillBox(RectV2(0, 0, W, H), FCol_BG);
  { Taken before the picture block: the overlay reports the state the worker has
    already published, and reading the snapshot after the panel was filled would
    show a newer state than the one drawn around it. }
  V := Snapshot;
  { Measured once: the widest caption decides the column, so the value never
    starts inside the caption no matter what font size is in force. }
  if FValue_X <= 0 then
    begin
      FValue_X := Round(glView.Engine.GetTextSize('present size', C_Text)[0]) + 12;
      if FValue_X < C_Value_X then
          FValue_X := C_Value_X;
    end;

  Panel_W := Max(300, Min(400, W div 4));
  X0 := W - Panel_W;
  VX := C_Pad;
  VY := C_Pad;
  VW := X0 - C_Pad * 2;
  VH := H - C_Pad * 2 - C_Hint_H;
  if (VW > 60) and (VH > 60) then
    begin
      if (FPresent <> nil) and (FPresent.Width > 1) and (FPresent.Height > 1) then
        begin
          SW := FPresent.Width;
          SH := FPresent.Height;
          { Math.Min, not Min: the Windows unit declares Min as a LongInt function and    would win over Math.Min for two integers. }
          Scale := Math.Min(VW / SW, VH / SH);
          DW := Round(SW * Scale) * FScale_Pct div 100;
          DH := Round(SH * Scale) * FScale_Pct div 100;
          DX := VX + (VW - DW) div 2;
          DY := VY + (VH - DH) div 2;
          { The one line that replaces StretchBlt: the frame is a texture and the
            rasterizer does the scaling.  Sour is in picture pixels, Dest in
            client pixels, so the aspect ratio is preserved by the two rects. }
          glView.Engine.DrawPicture(FPresent, RectV2(0, 0, SW, SH),
            RectV2(DX, DY, DX + DW, DY + DH), 1);
          glView.Engine.DrawBox(RectV2(DX, DY, DX + DW, DY + DH), FCol_Edge, 1);
        end
      else if FLoad_Error <> '' then
        begin
          { Nothing can play, and the reason is not the network: say it in red at
            the centre, where a person looks first. }
          glView.Engine.DrawText(Mark_Color('CANNOT START', FCol_Bad),
            C_Text, RectV2(VX, VY + VH div 2 - 70, VX + VW, VY + VH div 2 - 40), FCol_Dim, True);
          glView.Engine.DrawText(Mark_Color(FLoad_Error, FCol_Bad),
            C_Small, RectV2(VX, VY + VH div 2 - 34, VX + VW, VY + VH div 2 - 6), FCol_Dim, True);
          glView.Engine.DrawText('copy the 7 ffmpeg DLLs next to this exe, then start it again',
            C_Small, RectV2(VX, VY + VH div 2 - 2, VX + VW, VY + VH div 2 + 26), FCol_Dim, True);
        end
      else
        begin
          { The block is kept tight around the vertical centre: one line of alarm,
            one line of state and reconnects, one line of address. }
          glView.Engine.DrawText(Mark_Color('NO SIGNAL', FCol_Warn) + '   no decoded picture yet',
            C_Text, RectV2(VX, VY + VH div 2 - 74, VX + VW, VY + VH div 2 - 44), FCol_Dim, True);
          { Separate lines on purpose: one long centred string cannot be shortened
            by Fit_Text without also shortening its markup. }
          glView.Engine.DrawText(Mark_Color(V.State, FCol_Warn) + '   reconnect ' +
            Mark_Color(Format('%d', [V.Reconnects]), FCol_Text),
            C_Small, RectV2(VX, VY + VH div 2 - 36, VX + VW, VY + VH div 2 - 8), FCol_Dim, True);
          glView.Engine.DrawText(Mark_Color(Fit_Text(FUrl, C_Small, VW - 40), FCol_Text),
            C_Small, RectV2(VX, VY + VH div 2 - 4, VX + VW, VY + VH div 2 + 24), FCol_Dim, True);
        end;
      { The demo is opened by a person as often as it is launched headless, so the
        window carries its own instructions instead of hiding them in a README.
        No pipe characters here on purpose: '|' delimits a style run, and an
        invalid run such as "| -url:<addr> |" is emitted as text when drawn but
        removed from the width when measured, so Fit_Text under-measures it and
        the line overruns the video area.  A middle dot is unambiguous. }
      glView.Engine.DrawText(Fit_Text(
        'auto-connect on start  ·  -url:<addr> other source  ·  -auto:<sec> run N s then exit  ·  -scale:<10..100> present size',
        C_Small, VW), C_Small, RectV2(VX, H - C_Pad - 18, VX + VW, H - C_Pad), FCol_Dim, False);
    end;

  glView.Engine.FillBox(RectV2(X0, 0, W, H), FCol_Panel);
  glView.Engine.FillBox(RectV2(X0, 0, X0 + 2, H), FCol_Edge);

  { V was taken at the top of the frame, so the old duplicate assignment is gone. }
  Y := C_Pad - 4;
  glView.Engine.DrawText('907  LIVE PULL / OPENGL', C_Text,
    RectV2(X0 + C_Pad, Y, W - C_Pad, Y + C_Row), FCol_Head, False);
  Inc(Y, C_Row + 8);

  if V.Running then
      State_Color := FCol_Good
  else if V.State = 'open failed' then
      State_Color := FCol_Bad
  else
      State_Color := FCol_Text;

  Panel_Row(Y, 'state', Mark_Color(V.State, State_Color), FCol_Text);
  if FLoad_Error <> '' then
      Panel_Row(Y, 'ffmpeg', Mark_Color('missing', FCol_Bad), FCol_Text);
  Panel_Row(Y, 'codec', V.Codec, FCol_Text);
  Panel_Row(Y, 'picture', V.Size_Text, FCol_Text);
  Panel_Row(Y, 'stream', Format('%d fps', [V.Stream_FPS]), FCol_Text);
  Panel_Row(Y, 'decoded', Format('%.1f fps', [V.Real_FPS]), FCol_Text);
  if V.Stream_FPS > 0 then
    begin
      if FPresent_FPS >= V.Stream_FPS * 0.9 then
          State_Color := FCol_Good
      else if FPresent_FPS >= V.Stream_FPS * 0.6 then
          State_Color := FCol_Warn
      else
          State_Color := FCol_Bad;
    end
  else
      State_Color := FCol_Text;
  Panel_Row(Y, 'presented', Mark_Color(Format('%.1f', [FPresent_FPS]), State_Color) + ' fps',
    FCol_Dim);
  Panel_Row(Y, 'frames', Format('%d', [V.Frames]), FCol_Text);
  Panel_Row(Y, 'worst gap', Format('%.0f ms', [V.Gap_Max_MS]), FCol_Text);
  Panel_Row(Y, 'copy', Format('%.1f ms', [FCopy_MS]), FCol_Text);
  Panel_Row(Y, 'gl flush', Format('%.1f ms', [FFlush_MS]), FCol_Text);
  Panel_Row(Y, 'gl swap', Format('%.1f ms', [FSwap_MS]), FCol_Text);
  Panel_Row(Y, 'draw', Format('%.1f ms', [FRender_MS]), FCol_Text);
  Panel_Row(Y, 'present size', Format('%d %%', [FScale_Pct]), FCol_Text);
  if V.Reconnects > 0 then
      State_Color := FCol_Warn
  else
      State_Color := FCol_Text;
  Panel_Row(Y, 'reconnect', Format('%d', [V.Reconnects]), State_Color);

  Inc(Y, 8);
  glView.Engine.FillBox(RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 1), FCol_Edge);
  Inc(Y, 10);
  glView.Engine.DrawText('GL', C_Small, RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 20), FCol_Cap, False);
  Inc(Y, 22);
  glView.Engine.DrawText(FGL_Renderer, C_Small, RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 20), FCol_Text, False);
  Inc(Y, 20);
  glView.Engine.DrawText(Format('max texture %d px', [FMax_Tex]), C_Small,
    RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 20), FCol_Dim, False);
  Inc(Y, 22);
  { The renderer name decides how the frames below should be read.  Microsoft's
    software rasterizer fills textured quads at roughly ten million pixels per
    second, so on such a host this presenter is bound by fill rate and not by the
    network; saying so in the window stops the reader blaming the stream. }
  if Pos('GDI Generic', FGL_Renderer) > 0 then
    begin
      glView.Engine.DrawText('software GL: fill bound', C_Small,
        RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 20), FCol_Warn, False);
      Inc(Y, 20);
    end;
  Inc(Y, 6);
  glView.Engine.DrawText('source', C_Small, RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 20), FCol_Cap, False);
  Inc(Y, 22);
  glView.Engine.DrawText(Fit_Text(FUrl, C_Small, Panel_W - C_Pad * 2), C_Small,
    RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 40), FCol_Text, False);
  Inc(Y, 44);
  if V.Last_Error <> '' then
      glView.Engine.DrawText(Fit_Text(V.Last_Error, C_Small, Panel_W - C_Pad * 2), C_Small,
        RectV2(X0 + C_Pad, Y, W - C_Pad, Y + 60), FCol_Bad, False);
end;

{ ------------------------------------------------------------- timer and files }

procedure TLivePullGLForm.tmrUiTimer(Sender: TObject);
var
  Span: TTimeTick;
  Shown: Integer;
begin
  { A tick that raises must not end an unattended run.  LCL would route the
    exception to Application.OnException, which terminates; a live demo whose
    numbers are its product should survive one bad Format string instead. }
  try
  { The reader reports through the global status queue, which only runs when the
    main thread pumps it; skipping this leaves the queue growing for the whole
    session and the log empty of library messages. }
  CheckDoStatus;
  Flush_Log;

  Span := GetTimeTick - FPresent_Window;
  if Span >= 1000 then
    begin
      Shown := FPresent_Count;
      FPresent_FPS := Shown * 1000 / Span;
      if Shown > 0 then
        begin
          FCopy_MS := FCopy_MS_Sum / Shown;
          FFlush_MS := FFlush_MS_Sum / Shown;
          FSwap_MS := FSwap_MS_Sum / Shown;
          FRender_MS := FRender_MS_Sum / Shown;
          FDraw_Calls_Per_Frame := FDraw_Calls_Last;
          { The split matters: on this host "gl flush" is the texel traffic and
            "gl swap" is the rasterizer presenting it, and a number that lumps
            them together says nothing about which one to attack.  Inside the
            texel traffic the backend now separates the CPU channel swap from
            the driver upload, because on a software rasterizer those are two
            different problems with two different fixes. }
          Log_Line(Format('present: decoded %.1f fps, presented %.1f fps, copy %.1f ms, flush %.1f ms, swap %.1f ms, draw %.1f ms, %.0f draw calls',
            [Snapshot.Real_FPS, FPresent_FPS, FCopy_MS, FFlush_MS, FSwap_MS, FRender_MS, FDraw_Calls_Per_Frame]));
          if GLStat_UploadTiles > 0 then
              Log_Line(Format('upload: %.1f tiles/frame, convert %.1f ms, texture %.1f ms, %.1f MB/s',
                [GLStat_UploadTiles / Shown,
                 GLStat_UploadConvertMs / GLStat_UploadTiles,
                 GLStat_UploadTexMs / GLStat_UploadTiles,
                 GLStat_UploadBytes / 1048576 * 1000 / Span]));
          GLStat_Reset_Uploads;
        end
      else
          Log_Line(Format('present: decoded %.1f fps, presented 0.0 fps (no paint reached the screen)',
            [Snapshot.Real_FPS]));
      FPresent_Window := GetTimeTick;
      FPresent_Count := 0;
      FCopy_MS_Sum := 0;
      FFlush_MS_Sum := 0;
      FSwap_MS_Sum := 0;
      FRender_MS_Sum := 0;
      FDraw_Count := 0;
    end;

  if FAuto_Seconds > 0 then
      Auto_Tick;

  { Keep the panel alive without frames.  A stream that never opens used to leave
    the window as a black rectangle, because every InvalidateGL came from a
    decoded picture; the demo then looked hung rather than disconnected.  Once a
    stream is up this fires only when frames stop arriving for a fifth of a
    second, so it does not compete with the video. }
  if GetTimeTick - FLast_Paint_Tick >= 200 then
    begin
      FLast_Paint_Tick := GetTimeTick;
      if glView <> nil then
          glView.InvalidateGL;
    end;
  except
    on E: Exception do
      begin
        FLogLock.Acquire;
        try
            if FLog.Count < 4000 then
                FLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  timer exception: ' + E.ClassName + ': ' + E.Message);
        finally
            FLogLock.Release;
          end;
      end;
    end;
end;

{ Reads the GL buffer back into a raster and saves it.  This is the honest
  evidence for a GL demo: it is what the renderer actually produced, text and
  picture together, not what the decoder thought it produced. }
function TLivePullGLForm.Save_GL_Frame(const FileName: string): Boolean;
var
  R: TMRaster;
  I: Integer;
begin
  Result := False;
  if not FGL_Info_Done then
      exit;
  { CaptureToRaster reads the framebuffer, so a frame must have been presented;
    two invalidate/process rounds make sure a paint got through even when the
    window was never activated. }
  for I := 1 to 2 do
    begin
      glView.InvalidateGL;
      Application.ProcessMessages;
    end;
  R := TMRaster.Create;
  try
    if not glView.CaptureToRaster(R, True) then
      begin
        Log_Line('gl capture returned false');
        exit;
      end;
    R.SaveToFile(FileName);
    Result := FileExists(FileName);
  finally
      DisposeObject(R);
    end;
end;

procedure TLivePullGLForm.Write_Evidence;
var
  T: TStringList;
begin
  if FFiles_Done then
      exit;
  FFiles_Done := True;
  if not Save_GL_Frame(Artifact('_frame.png')) then
      Log_Line('frame png write failed (nothing presented yet)');
  T := TStringList.Create;
  try
    { The authoritative log is the locked list: a control may still be one timer
      tick behind what the worker already wrote. }
    FLogLock.Acquire;
    try
        T.Assign(FLog);
    finally
        FLogLock.Release;
    end;
    T.SaveToFile(Artifact('_run.log'));
  finally
      Free;
  end;
end;

procedure TLivePullGLForm.Auto_Tick;
var
  Deadline: TTimeTick;
begin
  if FAuto_Done then
      exit;
  { Start_Play is called once from FormCreate, so this only records when the
    clock starts.  Calling Start_Play here as well would race with a worker that
    is already opening the stream. }
  if FAuto_Start = 0 then
    begin
      FAuto_Start := GetTimeTick;
      exit;
    end;
  if (GetTimeTick - FAuto_Start >= DWord(FAuto_Seconds) * 1000) then
    begin
      FAuto_Done := True;
      Stop_Play;
      { The read may be parked inside the socket timeout; wait for it, but only
        for the timeout plus a grace period.  An unattended run that never
        returns leaves a process behind that holds the exe and the log. }
      Deadline := GetTimeTick + C_Worker_Grace_MS;
      while FWorker_Busy and (GetTimeTick < Deadline) do
          TCompute.Sleep(20);
      if FWorker_Busy then
        begin
          Log_Line('worker did not stop in time, exiting anyway');
          FExit_Code := 4;
        end;
      Write_Evidence;
      { Terminate ends the message loop, which is what lets Application.Run
        return in the unattended path. }
      Application.Terminate;
    end;
end;

initialization
  { The form is streamed from the .lfm, and the streaming system resolves a
    component by class name.  The GL control's unit only declares Register for
    the IDE palette, so a run-time program has to register the class itself -
    without this line CreateForm fails with "unknown class TDrawEngine_OpenGL". }
  Classes.RegisterClass(TDrawEngine_OpenGL);

end.
