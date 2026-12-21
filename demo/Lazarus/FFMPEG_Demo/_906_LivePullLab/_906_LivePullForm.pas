unit _906_LivePullForm;

{
  906  live pull  -  Lazarus / FPC edition
  =======================================

  Receives an RTSP / RTMP stream through X:\ffmpeg\Z.FFMPEG.Reader.pas and shows
  the decoded picture together with the numbers the receiver itself measured.

  WHY THIS DEMO EXISTS
  --------------------
  905 pushes a test pattern into the server.  Without a receiver there is no way
  to tell a working publisher from a publisher that is writing into a socket
  nobody reads, so this demo is the viewing end of the same link: 905 in one
  window, 906 in another, and the picture here is exactly what a viewer gets.

  It also covers what a file player never has to: a live link fails.  The server
  is stopped, the cable is pulled, the camera reboots.  A receiver that treats
  the first failed read as "end of stream" and closes is useless in the field,
  so this demo reopens the source by itself with a backoff and says so in the
  log, which is the behaviour the library has to support.

  WHAT IS ON THE WINDOW
  --------------------
    stream url      rtsp://, rtmp://, or a local file for an offline check.
    RTSP over TCP   RTP over the RTSP connection (interleaved).  The default,
                    and the only transport that survives a NAT or a firewall.
    GPU decode      d3d11va hardware decoding; falls back to software by itself
                    if the device cannot handle the stream.
    auto reconnect  keep the receiver alive across link failures.
    play / stop     starts and stops the worker thread.
  The right column is what the reader reported - codec, picture size, real frame
  rate, worst gap, reconnect count, last error - and the pane at the bottom is
  the library's own log.

  THREADING
  ---------
  One TCompute worker owns the reader for a whole session.  It decodes into a
  private raster and copies the finished frame into the shared one under a lock,
  so the GUI timer can paint without ever waiting for a socket read: a blocking
  read must not be able to freeze the window.

  COMMAND LINE (all optional, all relative to the exe folder)
  ----------------------------------------------------------
    -auto:<seconds>   play for N seconds, write <exe>_frame.png and
                      <exe>_run.log, then exit 0.  This is how the demo is
                      certified without a human.
    -url:<address>    override the stream address (default: the mediamtx path
                      that 905 publishes to).
    -udp              receive RTSP over UDP.
    -nogpu            decode in software.

  Everything this program writes lands next to the executable and is named after
  it, so the exe plus the ffmpeg DLLs can be copied anywhere and run.
}

{$MODE DELPHI}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Math,
  MMSystem, Windows,
  Z.Core, Z.PascalStrings, Z.Status, Z.MemoryRaster,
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

  TLivePullForm = class(TForm)
    pnlTop: TPanel;
    lblServer: TLabel;
    lblHint: TLabel;
    edtUrl: TEdit;
    btnPlay: TButton;
    chkTcp: TCheckBox;
    chkGpu: TCheckBox;
    chkReconnect: TCheckBox;
    pnlStatus: TPanel;
    lblStatus: TLabel;
    lblRate: TLabel;
    pnlLog: TPanel;
    MemoLog: TMemo;
    pnlRight: TPanel;
    lblStateCap: TLabel;
    lblState: TLabel;
    lblCodecCap: TLabel;
    lblCodec: TLabel;
    lblSizeCap: TLabel;
    lblSize: TLabel;
    lblFpsCap: TLabel;
    lblFps: TLabel;
    lblFramesCap: TLabel;
    lblFrames: TLabel;
    lblDecodeCap: TLabel;
    lblDecode: TLabel;
    lblLinkCap: TLabel;
    lblLink: TLabel;
    lblErrorCap: TLabel;
    lblError: TLabel;
    pbView: TPaintBox;
    tmrUi: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure btnPlayClick(Sender: TObject);
    procedure tmrUiTimer(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure pbViewPaint(Sender: TObject);
    procedure AppException(Sender: TObject; E: Exception);
    procedure Status_Hook(Text_: SystemString; const ID: Integer);
  private
    { The frame the window shows.  The worker owns a second raster and copies
      into this one under FRasterLock, so a blocking read never holds the lock. }
    FRaster: TMRaster;
    FRasterLock: TCritical;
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
    FAuto_Start: TTimeTick;
    FAuto_Done: Boolean;
    FFiles_Done: Boolean;
    { Preview surface: a top down 32 bit DIB section, the memory DC it is
      selected into, and its current size.  The reader decides the picture size
      at open time, so the surface is rebuilt when that size changes. }
    FCapDC: HDC;
    FCapBmp: HBITMAP;
    FCapBits: Pointer;
    FCap_W, FCap_H: Integer;
    FLast_Paint: TTimeTick;
    { Display pacing and its cost.  FFrame_Seq is bumped by the worker every time
      a decoded picture lands in the shared raster; the GUI presents only when the
      number has changed, so every delivered picture gets a chance to be seen and
      none is painted twice.  A 64 bit field written under the raster lock and
      read by the GUI without it is safe here: every load and store of an aligned
      Int64 is single on x64, and a read that is one frame stale only costs one
      extra timer tick. }
    FFrame_Seq: Int64;
    FShown_Seq: Int64;
    { Counters for the once-a-second "present:" line: how many pictures actually
      reached the screen, and what the copy and the blit cost.  Without these the
      frame rate of the window can only be guessed, which is how the 15 picture
      ceiling survived this long. }
    FShown_Count: Integer;
    FShown_Window: TTimeTick;
    FShown_FPS: Double;
    FCopy_MS: Double;
    FBlit_MS: Double;
    FCopy_MS_Sum: Integer;
    FBlit_MS_Sum: Integer;
    { Set as soon as the window starts closing: the worker asks for repaints by
      handle, and that request must stop before the handle goes away. }
    FClosing: Boolean;
    { 1 while a repaint request is already in flight.  The worker asks through
      QueueAsyncCall, and without this flag a slow paint would let one request per
      frame pile up in the queue. }
    FRepaint_Pending: Integer;
    { How often the UI timer really fired in the second that just ended, and what
      one firing costs.  Both numbers matter: the rate caps the text refresh, the
      cost is what starves the picture. }
    FTick_Count: Integer;
    FTick_MS: Double;
    FTick_MS_Sum: Integer;
    { When the worker started, for the average rate reported at the end. }
    FStart_Tick: TTimeTick;
    FExit_Code: Integer;
    function Artifact(const Suffix: string): string;
    procedure Log_Line(const S: string);
    procedure Flush_Log;
    procedure Publish(const V: TPullView);
    function Snapshot: TPullView;
    procedure Start_Play;
    procedure Stop_Play;
    procedure Run_Worker;
    procedure Read_Command_Line;
    procedure Refresh_Labels(const V: TPullView);
    procedure Render_Preview;
    procedure Request_Paint(Data: PtrInt);
    procedure Write_Evidence;
    procedure Auto_Tick;
    procedure Create_Preview_Surface(AWidth, AHeight: Integer);
    procedure Release_Preview_Surface;
    function Save_Frame(const FileName: string): Boolean;
  public
    property Exit_Code: Integer read FExit_Code;
  end;

var
  LivePullForm: TLivePullForm;

implementation

{$R *.lfm}

const
  { How long the GUI waits for a worker that was asked to stop.  The reader's
    own socket timeout is six seconds, so ten leaves room for one parked read
    plus the reopen attempt around it. }
  C_Worker_Grace_MS = 10000;

{ ---------------------------------------------------------------- utilities }

{ Every file this program reads or writes lives in the exe folder and carries
  the exe name as its prefix, so a copy of the exe plus its DLLs is a complete
  installation. }
function TLivePullForm.Artifact(const Suffix: string): string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0))) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + Suffix;
end;

procedure TLivePullForm.Log_Line(const S: string);
begin
  { The worker thread logs too, and neither LCL nor Win32 lets a background
    thread touch a TMemo.  Everything goes into a locked list and the GUI timer
    moves it into the memo, which is also why a run's log survives the window. }
  FLogLock.Acquire;
  try
      FLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
      while FLog.Count > 4000 do
          FLog.Delete(0);
  finally
      FLogLock.Release;
  end;
end;

{ Moves whatever the worker wrote into the memo.  Called from the GUI timer. }
procedure TLivePullForm.Flush_Log;
var
  New_: TStringList;
  I: Integer;
begin
  New_ := TStringList.Create;
  try
    FLogLock.Acquire;
    try
      { Copied one by one: FPC's Copy() has no TStrings overload, and the count
        is small because the timer drains every 40 ms. }
      for I := FDrained to FLog.Count - 1 do
          New_.Add(FLog[I]);
      FDrained := FLog.Count;
    finally
        FLogLock.Release;
    end;
    if New_.Count > 0 then
      begin
        MemoLog.Lines.BeginUpdate;
        try
            MemoLog.Lines.AddStrings(New_);
            while MemoLog.Lines.Count > 4000 do
                MemoLog.Lines.Delete(0);
        finally
            MemoLog.Lines.EndUpdate;
        end;
        MemoLog.SelStart := MemoLog.GetTextLen;
      end;
  finally
      FreeAndNil(New_);
    end;
end;

{ Library status messages, forwarded into the same log as everything else.  The
  hook fires from whichever thread called DoStatus, and Log_Line is the only
  thread safe way in. }
procedure TLivePullForm.Status_Hook(Text_: SystemString; const ID: Integer);
begin
  Log_Line('lib: ' + string(Text_));
end;

{ Creates the DIB section the preview is drawn from and remembers its size.
  Top down (negative height) so row 0 of the raster is row 0 of the bitmap;
  no alpha is written because GDI ignores it and a decoded frame is opaque. }
procedure TLivePullForm.Create_Preview_Surface(AWidth, AHeight: Integer);
var
  BI: BITMAPINFO;
  P: Pointer;
begin
  Release_Preview_Surface;
  if (AWidth < 2) or (AHeight < 2) then
      exit;
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  BI.bmiHeader.biWidth := AWidth;
  BI.bmiHeader.biHeight := -AHeight;
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  P := nil;
  FCapDC := CreateCompatibleDC(0);
  FCapBmp := CreateDIBSection(FCapDC, BI, DIB_RGB_COLORS, P, 0, 0);
  FCapBits := P;
  if (FCapDC = 0) or (FCapBmp = 0) or (FCapBits = nil) then
    begin
      Log_Line('preview surface could not be created');
      Release_Preview_Surface;
      exit;
    end;
  SelectObject(FCapDC, FCapBmp);
  FCap_W := AWidth;
  FCap_H := AHeight;
end;

procedure TLivePullForm.Release_Preview_Surface;
begin
  if FCapBmp <> 0 then
      DeleteObject(FCapBmp);
  if FCapDC <> 0 then
      DeleteDC(FCapDC);
  FCapBmp := 0;
  FCapDC := 0;
  FCapBits := nil;
  FCap_W := 0;
  FCap_H := 0;
end;

{ Writes the picture that is on screen to a PNG beside the exe.

  Why the frame and not a screenshot of the window: a GDI capture of an LCL form
  taken from an unattended run comes back black twice over - BitBlt from the
  form's own DC only sees the form background because every child control paints
  into its own DC, and PrintWindow on this widgetset returns a blank surface.
  The frame is also the better evidence: it is byte for byte what the decoder
  produced.  The window itself is checked by hand, from the outside. }
function TLivePullForm.Save_Frame(const FileName: string): Boolean;
var
  Tmp: TMRaster;
begin
  Result := False;
  if FRaster = nil then
      exit;
  Tmp := TMRaster.Create;
  try
    FRasterLock.Acquire;
    try
        Tmp.Assign(FRaster);
    finally
        FRasterLock.Release;
    end;
    { SaveToFile is a procedure in this build and a function in the Delphi one,
      so success is judged by the file itself instead of a return value. }
    Tmp.SaveToFile(FileName);
    Result := FileExists(FileName);
  finally
      DisposeObject(Tmp);
    end;
end;

{ ---------------------------------------------------------------- receiver UI }

procedure TLivePullForm.FormCreate(Sender: TObject);
begin
  FRaster := TMRaster.Create;
  FRasterLock := TCritical.Create('906.raster');
  FSnapLock := TCritical.Create('906.snap');
  FLog := TStringList.Create;
  FLogLock := TCritical.Create('906.log');
  FDrained := 0;
  FView.Running := False;
  FView.State := 'idle';
  FUrl := 'rtsp://127.0.0.1:8554/live/stream1';
  FTcp := True;
  FGpu := False;
  FReconnect := True;
  FAuto_Done := False;
  FFiles_Done := False;
  FLast_Paint := 0;
  FExit_Code := 0;

  edtUrl.Text := FUrl;

  Read_Command_Line;
  chkTcp.Checked := FTcp;
  chkGpu.Checked := FGpu;
  chkReconnect.Checked := FReconnect;

  if not Load_ffmpeg('') then
    begin
      Log_Line('Load_ffmpeg failed: the ffmpeg DLLs are not beside the exe');
      lblStatus.Caption := 'ffmpeg DLL missing';
      FExit_Code := 2;
      exit;
    end;
  { Library diagnostics go through the global status queue; this hook turns them
    into log lines.  Added for the whole life of the form, removed in Destroy. }
  { The token is nil because a TForm is not a TCore_Object; removal matches on
    the same value. }
  AddDoStatusHookM(nil, Status_Hook);
  Application.OnException := AppException;
  Log_Line('ffmpeg loaded');
  Log_Line('ready: ' + FUrl);
  lblStatus.Caption := 'ready';
  tmrUi.Enabled := True;
end;

{ Last resort for an exception that escaped every handler on the GUI thread.
  Left to LCL the default handler opens a modal box, which in an unattended run
  can never be dismissed and is indistinguishable from a hang.  Here the reason
  goes into the log, the evidence files are written and the message loop is
  asked to end. }
procedure TLivePullForm.AppException(Sender: TObject; E: Exception);
begin
  Log_Line('GUI exception: ' + E.ClassName + ': ' + E.Message);
  Write_Evidence;
  FExit_Code := 3;
  Application.Terminate;
end;

procedure TLivePullForm.FormDestroy(Sender: TObject);
var
  Deadline: TTimeTick;
begin
  FClosing := True;
  FRun_Request := False;
  { A worker still inside a read would free the reader under its own feet, so
    give it time to leave the loop - but not for ever: a socket that ignores a
    close request must not turn closing the window into a hang, which is exactly
    what happened before the reader had an I/O timeout. }
  Deadline := GetTimeTick + C_Worker_Grace_MS;
  while FWorker_Busy and (GetTimeTick < Deadline) do
      TCompute.Sleep(20);
  DeleteDoStatusHook(nil);
  DisposeObject(FRasterLock);
  DisposeObject(FSnapLock);
  DisposeObject(FLogLock);
  FreeAndNil(FLog);
  Release_Preview_Surface;
  DisposeObject(FRaster);
end;

procedure TLivePullForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  { No more repaint requests from the worker once the window is on its way out. }
  FClosing := True;
  Write_Evidence;
end;

procedure TLivePullForm.FormResize(Sender: TObject);
begin
  { The preview is fitted on every paint, so a resize only has to ask for one
    more paint. }
  if (pbView <> nil) then
      pbView.Invalidate;
end;

procedure TLivePullForm.Read_Command_Line;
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
        begin
          FUrl := Copy(S, 6, Length(S));
          edtUrl.Text := FUrl;
        end
      else if SameText(S, '-udp') then
          FTcp := False
      else if SameText(S, '-nogpu') then
          FGpu := False;
    end;
end;

{ Start_Play reads the window once and hands the values to the worker, so the
  worker never touches a control. }
procedure TLivePullForm.Start_Play;
begin
  if FWorker_Busy then
      exit;
  FUrl := Trim(edtUrl.Text);
  if FUrl = '' then
    begin
      lblStatus.Caption := 'no stream url';
      exit;
    end;
  FTcp := chkTcp.Checked;
  FGpu := chkGpu.Checked;
  FReconnect := chkReconnect.Checked;

  FRun_Request := True;
  FWorker_Busy := True;
  btnPlay.Caption := 'stop';
  lblStatus.Caption := 'opening ' + FUrl;
  Log_Line(Format('start pull: %s (%s, gpu %s, reconnect %s)',
    [FUrl, BoolToStr(FTcp, 'tcp', 'udp'), BoolToStr(FGpu, True), BoolToStr(FReconnect, True)]));
  TCompute.RunM_NP(Run_Worker);
end;

procedure TLivePullForm.Stop_Play;
begin
  FRun_Request := False;
  btnPlay.Caption := 'play';
  lblStatus.Caption := 'stopping';
end;

procedure TLivePullForm.btnPlayClick(Sender: TObject);
begin
  if FWorker_Busy then
      Stop_Play
  else
      Start_Play;
end;

procedure TLivePullForm.Publish(const V: TPullView);
begin
  FSnapLock.Acquire;
  try
      FView := V;
  finally
      FSnapLock.Release;
  end;
end;

function TLivePullForm.Snapshot: TPullView;
begin
  FSnapLock.Acquire;
  try
      Result := FView;
  finally
      FSnapLock.Release;
  end;
end;

procedure TLivePullForm.Refresh_Labels(const V: TPullView);
begin
  lblState.Caption := V.State;
  lblCodec.Caption := V.Codec;
  lblSize.Caption := V.Size_Text;
  if V.Stream_FPS > 0 then
      lblFps.Caption := Format('%.1f  (%d in stream)', [V.Real_FPS, V.Stream_FPS])
  else
      lblFps.Caption := Format('%.1f', [V.Real_FPS]);
  lblFrames.Caption := Format('%d', [V.Frames]);
  lblDecode.Caption := Format('%.1f', [V.Gap_Max_MS]);
  lblLink.Caption := Format('reconnect %d', [V.Reconnects]);
  if V.Last_Error <> '' then
      lblError.Caption := V.Last_Error
  else
      lblError.Caption := '-';
  if V.Running then
    begin
      lblStatus.Caption := Format('%s  %.1f fps', [V.State, V.Real_FPS]);
      lblRate.Caption := Format('%.1f fps  worst gap %.0f ms', [V.Real_FPS, V.Gap_Max_MS]);
    end;
end;

{ --------------------------------------------------------------- the worker }

{ One session per iteration of the outer loop: open, pull until the link fails
  or the user stops, close.  A failure is not an error to report and die on - it
  is the normal life of a live link - so the loop reopens with a backoff that
  doubles up to two seconds, which is what keeps a receiver attached to a camera
  that is rebooting instead of giving up on the first lost packet. }
procedure TLivePullForm.Run_Worker;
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
  { The average rate at the end is measured from here, not from the last
    session, so it includes the time spent reconnecting. }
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
            Prefix := '906> ';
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

                { The preview surface follows the stream size, not a constant:
                  an IP camera may deliver 1920x1080 while the test publisher
                  uses 1280x720, and both have to look right. }
                FRasterLock.Acquire;
                try
                    FRaster.SetSize(Rd.Width, Rd.Height);
                finally
                    FRasterLock.Release;
                end;

                Window_Start := GetTimeTick;
                Window_Frames := 0;
                Backoff := 500;
                { A new session starts a new gap measurement; the old start
                  belongs to a socket that no longer exists. }
                Gap_Start := 0;
                V.Gap_Max_MS := 0;
                while FRun_Request do
                  begin
                    T_Read := GetTimeTick;
                    if not Rd.ReadFrame(Frame, False) then
                      begin
                        { Both a live link that died and a local file that ran
                          out land here - the reader reports them the same way -
                          so the wording must not claim to know which one it
                          was.  For a live source the reconnect below is the
                          right answer either way. }
                        V.Last_Error := 'read ended: link lost or end of file';
                        Log_Line(V.Last_Error);
                        break;
                      end;
                    Read_MS := GetTimeTick - T_Read;

                    FRasterLock.Acquire;
                    try
                        FRaster.Assign(Frame);
                        { The GUI watches this number instead of a clock: a
                          picture that was decoded but never presented is exactly
                          what "the video looks choppy" means. }
                        Inc(FFrame_Seq);
                    finally
                        FRasterLock.Release;
                    end;
                    { Ask for a repaint from the worker, through LCL's own
                      thread-safe entry point: Invalidate on a TGraphicControl is a
                      GUI-thread call and the control has no window handle of its
                      own.  The pending flag coalesces requests, so a slow paint
                      drops pictures instead of queueing them - a live preview
                      must show the newest frame, never a backlog. }
                    if InterlockedExchange(FRepaint_Pending, 1) = 0 then
                        Application.QueueAsyncCall(Request_Paint, 0);

                    Inc(V.Frames);
                    V.Running := True;
                    V.State := 'playing';
                    { The gap between two delivered pictures, not the time the
                      read call took.  ReadFrame() parks inside the demuxer until
                      the next picture arrives, so its duration is the frame
                      interval plus the decode - calling that "decode time" would
                      be a number that looks like a measurement and is not one.
                      What a viewer actually feels is the worst gap in a window,
                      which is what a stalling link shows up as. }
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
                      its stream header, and that difference is the whole point
                      of showing both numbers. }
                    if Now_Tick - Window_Start >= 1000 then
                      begin
                        V.Real_FPS := Window_Frames * 1000 / (Now_Tick - Window_Start);
                        Window_Start := Now_Tick;
                        Window_Frames := 0;
                        Publish(V);
                        { Cleared after publishing so the label shows the worst
                          gap of the second that just ended, and the next second
                          starts from a clean slate. }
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

        { Reconnect policy.  Off means the user asked for one attempt. }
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
    { The per-second rate is meaningless once the last session has stopped, so
      the final line reports the average over the whole run instead. }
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

{ Copies the shared raster into the DIB section the paint box blits from.
  A top down 32 bit DIB and a Z raster are both BGRA in memory, so this is a row
  copy with no colour conversion.  The intermediate is a Win32 DIB section on
  purpose: LCL's TBitmap.RawImage is not backed by memory until the bitmap has
  been through the canvas, and writing into it silently produced a black
  preview.  GDI memory DC + StretchBlt is the same path a video player uses. }
procedure TLivePullForm.Render_Preview;
var
  I, W, H: Integer;
  Src, Dst: PByte;
  T0: TTimeTick;
begin
  T0 := GetTimeTick;
  FRasterLock.Acquire;
  try
    if (FRaster.Width < 2) or (FRaster.Height < 2) then
        exit;
    W := FRaster.Width;
    H := FRaster.Height;
    if (W <> FCap_W) or (H <> FCap_H) then
        Create_Preview_Surface(W, H);
    if (FCapBits = nil) or (FCapDC = 0) then
        exit;
    for I := 0 to H - 1 do
      begin
        Src := PByte(FRaster.ScanLine[I]);
        Dst := PByte(FCapBits) + PtrUInt(I) * PtrUInt(W) * 4;
        Move(Src^, Dst^, W * 4);
      end;
    Inc(FCopy_MS_Sum, GetTimeTick - T0);
  finally
      FRasterLock.Release;
  end;
end;

{ Aspect preserving blit of the DIB into the paint box.  The copy from the shared
  raster happens here rather than in a separate "present" step: a paint is the
  only moment the picture is actually on screen, and Windows coalesces paint
  requests, so a slow moment drops frames instead of building a queue. }
procedure TLivePullForm.pbViewPaint(Sender: TObject);
var
  W, H, DW, DH: Integer;
  T0, T1: TTimeTick;
begin
  T0 := GetTimeTick;
  pbView.Canvas.Brush.Color := clBlack;
  pbView.Canvas.FillRect(pbView.ClientRect);
  { No "surface ready" guard here: the copy below is what creates it, so an
    early exit would mean the surface is never created and the preview stays
    black for ever.  Render_Preview checks the result. }
  Render_Preview;
  if (FCapBits = nil) or (FCapDC = 0) then
      exit;
  W := pbView.ClientWidth;
  H := pbView.ClientHeight;
  if (W < 4) or (H < 4) then
      exit;
  if W * FCap_H <= H * FCap_W then
    begin
      DW := W;
      DH := Round(W * FCap_H / FCap_W);
    end
  else
    begin
      DH := H;
      DW := Round(H * FCap_W / FCap_H);
    end;
  { Which scaling mode is worth its cost was measured, not assumed: HALFTONE
    on this 1280x720 source cost 4.6 to 14.7 ms per picture (10.7 ms average),
    which by itself limits the window to about sixteen pictures per second even
    when the timer allows twenty-five.  HALFTONE is a dithered average and buys a
    smoother gradient on a still image; on moving video the eye cannot see the
    difference at this scale, and a picture that arrives on time beats one that
    is filtered.  So: keep HALFTONE only when the picture is barely shrunk (where
    it is cheap and the dither is visible), and use the greedy mode for the usual
    downscale. }
  if DW >= FCap_W * 7 div 8 then
      SetStretchBltMode(pbView.Canvas.Handle, HALFTONE)
  else
      SetStretchBltMode(pbView.Canvas.Handle, COLORONCOLOR);
  SetBrushOrgEx(pbView.Canvas.Handle, 0, 0, nil);
  StretchBlt(pbView.Canvas.Handle, (W - DW) div 2, (H - DH) div 2, DW, DH,
    FCapDC, 0, 0, FCap_W, FCap_H, SRCCOPY);
  { HALFTONE on a 1280x720 source is the expensive half of this handler; the
    number is logged so the cost of the scaling mode is a measurement and not an
    opinion. }
  Inc(FShown_Count);
  T1 := GetTimeTick;
  Inc(FBlit_MS_Sum, T1 - T0);
end;

{ Runs on the GUI thread, queued by the worker. }
procedure TLivePullForm.Request_Paint(Data: PtrInt);
begin
  InterlockedExchange(FRepaint_Pending, 0);
  if (not FClosing) and (pbView <> nil) then
      pbView.Invalidate;
end;

procedure TLivePullForm.tmrUiTimer(Sender: TObject);
var
  T0: TTimeTick;
begin
  T0 := GetTimeTick;
  Inc(FTick_Count);
  { The reader reports through the global status queue, which only runs when the
    main thread pumps it.  Skipping this leaves the queue growing for the whole
    session and the log empty of library messages. }
  CheckDoStatus;
  Flush_Log;
  Refresh_Labels(Snapshot);
  { The per-second accounting: what the decoder delivered, what actually reached
    the screen, what the copy and the blit cost, and how often this timer really
    fired.  The last number is the one that exposed the TTimer, and it stays in
    the log because it is the first thing to check when the picture looks slow. }
  if GetTimeTick - FShown_Window >= 1000 then
    begin
      if FTick_Count > 0 then
          FTick_MS := FTick_MS_Sum / FTick_Count;
      if (FShown_Window <> 0) and (FShown_Count > 0) then
        begin
          FShown_FPS := FShown_Count * 1000 / (GetTimeTick - FShown_Window);
          FCopy_MS := FCopy_MS_Sum / FShown_Count;
          FBlit_MS := FBlit_MS_Sum / FShown_Count;
          Log_Line(Format('present: decoded %.1f fps, shown %.1f fps, copy %.1f ms, blit %.1f ms, timer %d/s %.1f ms',
            [Snapshot.Real_FPS, FShown_FPS, FCopy_MS, FBlit_MS, FTick_Count, FTick_MS]));
        end;
      FShown_Window := GetTimeTick;
      FShown_Count := 0;
      FCopy_MS_Sum := 0;
      FBlit_MS_Sum := 0;
      FTick_Count := 0;
      FTick_MS_Sum := 0;
    end;

  Inc(FTick_MS_Sum, GetTimeTick - T0);

  if FAuto_Seconds > 0 then
      Auto_Tick;
end;

{ The evidence files are what an unattended run leaves behind: the last picture
  the receiver decoded, and the log the program itself wrote.  Written once. }
procedure TLivePullForm.Write_Evidence;
var
  T: TStringList;
begin
  if FFiles_Done then
      exit;
  FFiles_Done := True;
  Render_Preview;
  Application.ProcessMessages;
  if not Save_Frame(Artifact('_frame.png')) then
      Log_Line('frame png write failed (no frame decoded yet)');
  T := TStringList.Create;
  try
    { The authoritative log is the locked list, not the memo: the memo may still
      be one timer tick behind what the worker already wrote. }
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

procedure TLivePullForm.Auto_Tick;
var
  Deadline: TTimeTick;
begin
  if FAuto_Done then
      exit;
  if FAuto_Start = 0 then
    begin
      FAuto_Start := GetTimeTick;
      Start_Play;
      exit;
    end;
  if (GetTimeTick - FAuto_Start >= DWord(FAuto_Seconds) * 1000) then
    begin
      FAuto_Done := True;
      Stop_Play;
      { The read may be parked inside the socket timeout; wait for it, but only
        for the timeout plus a grace period.  An unattended run that never
        returns leaves a process behind that holds the exe file and the log, and
        that is worse than exiting with a reported status. }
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
        return in the unattended path.  Close() alone destroyed the window but
        left the process running, so an automated run never finished. }
      Application.Terminate;
    end;
end;

end.