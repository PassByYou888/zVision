unit _905_LivePushForm;

{
  905  live push  -  Lazarus / FPC edition
  =======================================

  Publishes a generated test pattern to an RTMP or RTSP server through
  X:\ffmpeg\Z.FFMPEG.Pusher.pas and shows what the publisher is doing while it
  does it.

  WHY THIS DEMO EXISTS
  --------------------
  The Delphi twin (_179_ffmpeg_pusher_LivePush, S:\ZAI_Demo) proves the library
  under FMX.  This is the same job under LCL/FPC, which is the other half of the
  "one library, two compilers" requirement: the publisher unit has to compile
  and behave identically in both toolchains, so both have a demo that a person
  can run and look at.

  WHAT IS ON THE WINDOW
  --------------------
    server url      anything libavformat understands: rtmp://, rtsp://, srt://,
                    udp:// or a local file name for an offline check.
    codec           H.264 (libx264) or H.265 (libx265).
    kbit/s          video bit rate; the audio rate is fixed at 128 kbit/s.
    1 kHz tone      sends a -22 dBFS line-up tone, the signal a broadcast chain
                    is aligned with.  Off means video only.
    reconnect       lets the pusher reopen the socket by itself after a link
                    failure, with exponential backoff and a forced IDR.
    push / stop     starts and stops the worker thread.
  The right hand column is the publisher's own statistics - the same numbers
  the library reports to any caller - and the pane at the bottom is its log.

  THREADING
  ---------
  One TCompute worker owns the pusher for the whole session: it builds a frame
  into the raster, encodes, muxes and paces itself to the frame rate.  The GUI
  timer only copies a snapshot that the worker publishes under a lock, so the
  window can be dragged or resized while a stream is running and the capture
  loop never waits for a paint.

  COMMAND LINE (all optional, all relative to the exe folder)
  ----------------------------------------------------------
    -auto:<seconds>   push for N seconds, write <exe>_frame.png and
                      <exe>_run.log, then exit 0.  This is how the demo is
                      certified without a human.
    -url:<address>    override the server address (default rtmp to mediamtx).
    -codec:h265       start with H.265.
    -notone           video only: clears the tone box, so no audio encoder and
                      no audio stream is published at all.
    -keepalive        let the supervisor restart the session after a failure.
    -noreconnect      fail fast instead of retrying inside the pusher.

  Everything this program writes lands next to the executable and is named
  after it, so the exe plus the ffmpeg DLLs can be copied anywhere and run.
}

{$MODE DELPHI}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Math,
  MMSystem, Windows,
  Z.Core, Z.PascalStrings, Z.Status, Z.MemoryRaster,
  Z.FFMPEG, Z.FFMPEG.Pusher;

type
  { What the worker publishes for the window; copied, never shared. }
  TPushView = record
    Running: Boolean;
    State: string;
    Encoder: string;
    Live_Seconds: Double;
    Frames_Pushed: Int64;
    Frames_Dropped: Int64;
    Key_Frames: Int64;
    Audio_Packets: Int64;
    KBps: Double;
    Connect_Count: Integer;
    Reconnect_Count: Integer;
    Write_Errors: Integer;
    Last_Error: string;
  end;

  TLivePushForm = class(TForm)
    pnlTop: TPanel;
    lblServer: TLabel;
    edtUrl: TEdit;
    lblCodec: TLabel;
    cboCodec: TComboBox;
    lblRate: TLabel;
    edtRate: TEdit;
    chkTone: TCheckBox;
    chkReconnect: TCheckBox;
    btnPush: TButton;
    pnlRight: TPanel;
    lblStateCap: TLabel;
    lblState: TLabel;
    lblEncoderCap: TLabel;
    lblEncoder: TLabel;
    lblLiveCap: TLabel;
    lblLive: TLabel;
    lblFramesCap: TLabel;
    lblFrames: TLabel;
    lblDropCap: TLabel;
    lblDrop: TLabel;
    lblKeyCap: TLabel;
    lblKey: TLabel;
    lblAudioCap: TLabel;
    lblAudio: TLabel;
    lblNetCap: TLabel;
    lblNet: TLabel;
    lblErrorCap: TLabel;
    lblError: TLabel;
    pnlStatus: TPanel;
    lblStatus: TLabel;
    lblKBps: TLabel;
    pnlLog: TPanel;
    MemoLog: TMemo;
    pbView: TPaintBox;
    tmrUi: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure btnPushClick(Sender: TObject);
    procedure tmrUiTimer(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure pbViewPaint(Sender: TObject);
    procedure AppException(Sender: TObject; E: Exception);
  private
    FRaster: TMRaster;
    FRasterLock: TCritical;
    FSnapshot: TPushView;
    FSnapLock: TCritical;
    { The log lives here, behind a lock, because the worker thread writes it. }
    FLog: TStringList;
    FLogLock: TCritical;
    FDrained: Integer;
    FRun: Boolean;
    FRun_Request: Boolean;
    FWorker_Busy: Boolean;
    FCodec: TAVCodecID;
    FBitrate: Int64;
    FTone: Boolean;
    FReconnect: Boolean;
    FUrl: string;
    FAuto_Seconds: Integer;
    FAuto_Start: TTimeTick;
    FAuto_Done: Boolean;
    FFiles_Done: Boolean;
    { Preview surface: a top down 32 bit DIB section and the memory DC it is
      selected into. }
    FCapDC: HDC;
    FCapBmp: HBITMAP;
    FCapBits: Pointer;
    FLast_Paint: TTimeTick;
    FExit_Code: Integer;
    { ---- unattended operation -------------------------------------------------
      A push session that runs for days is not the same program as a demo that
      runs for one minute.  Three things are needed and none of them is about
      encoding: the worker has to be restarted when it dies, a worker that hangs
      has to be restarted too, and the log has to exist on disk before the
      process ends rather than only after it ends. }
    FKeep_Alive: Boolean;
    FLive: Boolean;
    FSupervisor_Restarts: Integer;
    FStall_Restarts: Integer;
    FNext_Restart_Tick: TTimeTick;
    FLast_Frames: Int64;
    FLast_Progress_Tick: TTimeTick;
    FHeartbeat_Tick: TTimeTick;
    FFile_Drained: Integer;
    FFile_Tick: TTimeTick;
    procedure Log_Line(const S: string);
    procedure Flush_Log;
    procedure Publish(const V: TPushView);
    function Snapshot: TPushView;
    procedure Start_Push;
    procedure Stop_Push;
    procedure Run_Worker;
    procedure Build_Frame(R: TMRaster; const Index: Int64; const Elapsed: Double);
    procedure Read_Command_Line;
    procedure Refresh_Labels(const V: TPushView);
    procedure Render_Preview;
    procedure Write_Evidence;
    procedure Auto_Tick;
    procedure Supervise;
  procedure Status_Hook(Text_: SystemString; const ID: Integer);
    procedure Restart_Worker(const Reason_: string);
    procedure Heartbeat;
    procedure Flush_Log_To_File(const Force: Boolean);
    function Artifact(const Suffix: string): string;
    function Codec_Text: string;
    function Save_Frame(const FileName: string): Boolean;
    procedure Create_Preview_Surface;
    procedure Release_Preview_Surface;
  public
    property Exit_Code: Integer read FExit_Code;
  end;

var
  LivePushForm: TLivePushForm;

implementation

{$R *.lfm}

const
  C_Width = 1280;
  C_Height = 720;
  C_FPS = 25;
  { Unattended policy.  A picture every 40 ms is expected, so a whole second
    without a pushed frame already means the worker is not doing its job; the
    restart threshold is deliberately generous (ten seconds) because a link that
    is being retried legitimately produces no frames either, and a restart would
    only throw away the reconnect that was about to succeed. }
  C_Stall_Restart_MS = 10000;
  { Restart backoff after the worker has died, doubling up to the cap. }
  C_Supervisor_Delay_MS = 1000;
  C_Supervisor_Max_Delay_MS = 15000;
  { Liveness line in the log, and how often the log is pushed to disk. }
  C_Heartbeat_MS = 10000;
  C_File_Flush_MS = 3000;

{ ---------------------------------------------------------------- utilities }

{ Every file this program reads or writes lives in the exe folder and carries
  the exe name as its prefix, so a copy of the exe plus its DLLs is a complete
  installation. }
function TLivePushForm.Artifact(const Suffix: string): string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0))) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + Suffix;
end;

procedure TLivePushForm.Log_Line(const S: string);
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
procedure TLivePushForm.Flush_Log;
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

{ The colour helper.  A TRColor is the packed record TBGRAColorEntry =
  (B, G, R, A), so byte 0 is BLUE and byte 2 is RED.  Building the word as
  "r or (g shl 8) or (b shl 16)" yields RGBA instead, and the published stream
  then shows red and blue swapped - measured with ffmpeg, not guessed.  Z's own
  RColor() overload set collides with the "RColor(var R,G,B)" procedure in this
  compiler, so the fields are assigned the same way RColor does internally. }
function Col(r, g, b: Byte): TRColor; inline;
var
  E: TRColorEntry;
begin
  E.B := b;
  E.G := g;
  E.R := r;
  E.A := $FF;
  Result := TRasterColor(E.BGRA);
end;

{ Forces the alpha byte of every pixel to opaque.  A GDI capture into a 32 bit
  DIB leaves alpha at zero, and a Z raster saved as PNG keeps that alpha. }
procedure Fill_Alpha(Line: PByte; Count: Integer);
var
  I: Integer;
begin
  for I := 0 to Count - 1 do
      Line[I * 4 + 3] := $FF;
end;

{ Creates the DIB section the preview is drawn from.  Top down (negative
  height) so row 0 of the raster is row 0 of the bitmap; no alpha is written
  because GDI ignores it and the raster already carries $FF. }
procedure TLivePushForm.Create_Preview_Surface;
var
  BI: BITMAPINFO;
  P: Pointer;
begin
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  BI.bmiHeader.biWidth := C_Width;
  BI.bmiHeader.biHeight := -C_Height;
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
end;

procedure TLivePushForm.Release_Preview_Surface;
begin
  if FCapBmp <> 0 then
      DeleteObject(FCapBmp);
  if FCapDC <> 0 then
      DeleteDC(FCapDC);
  FCapBmp := 0;
  FCapDC := 0;
  FCapBits := nil;
end;

function TLivePushForm.Codec_Text: string;
begin
  if FCodec = AV_CODEC_ID_HEVC then
      Result := 'H.265'
  else
      Result := 'H.264';
end;

{ Writes the picture that is being published to a PNG beside the exe.

  Why the frame and not a screenshot of the window: a GDI capture of an LCL form
  taken from an unattended run comes back black twice over - BitBlt from the
  form's own DC only sees the form background because every child control paints
  into its own DC, and PrintWindow on this widgetset returns a blank surface.
  The frame is also the better evidence: it is byte for byte what a viewer of the
  stream receives, and the run log next to it says what the publisher was doing
  while that frame was on the wire.  The window itself is checked by hand, with
  a screenshot taken from the outside. }
function TLivePushForm.Save_Frame(const FileName: string): Boolean;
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

{ ------------------------------------------------------------- publisher UI }

procedure TLivePushForm.FormCreate(Sender: TObject);
var
  P: string;
begin
  FRaster := TMRaster.Create;
  FRaster.SetSize(C_Width, C_Height, Col(16, 18, 24));
  FRasterLock := TCritical.Create('905.raster');
  FSnapLock := TCritical.Create('905.snap');
  FLog := TStringList.Create;
  FLogLock := TCritical.Create('905.log');
  FDrained := 0;
  Create_Preview_Surface;
  FSnapshot.Running := False;
  FSnapshot.State := 'idle';
  FCodec := AV_CODEC_ID_H264;
  FBitrate := 2500000;
  FTone := True;
  FReconnect := True;
  FUrl := 'rtmp://127.0.0.1:1935/live/stream1';
  FAuto_Done := False;
  FFiles_Done := False;
  FLast_Paint := 0;
  FExit_Code := 0;
  FKeep_Alive := False;
  FLive := False;
  FSupervisor_Restarts := 0;
  FStall_Restarts := 0;
  FNext_Restart_Tick := 0;
  FLast_Frames := -1;
  FLast_Progress_Tick := GetTimeTick;
  FHeartbeat_Tick := 0;
  FFile_Drained := 0;
  FFile_Tick := 0;

  { 1 ms timer resolution: without it a 40 ms period becomes 47 ms and the
    publisher sees a 21 fps producer.  Given back in FormDestroy. }
  timeBeginPeriod(1);

  { The run log is emptied once here and then only appended to by
    Flush_Log_To_File.  A previous run's log must not be mistaken for this
    run's.  DeleteFile takes a PChar, so the name goes through a variable
    instead of a string expression. }
  P := Artifact('_run.log');
  if FileExists(P) then
      { Windows.DeleteFile wants a PChar and shadows the SysUtils one, which is
        what this call means. }
      SysUtils.DeleteFile(P);

  edtUrl.Text := FUrl;
  edtRate.Text := '2500';
  cboCodec.Items.Clear;
  cboCodec.Items.Add('H.264 (libx264)');
  cboCodec.Items.Add('H.265 (libx265)');
  cboCodec.ItemIndex := 0;

  Read_Command_Line;

  if not Load_ffmpeg('') then
    begin
      Log_Line('Load_ffmpeg failed: the ffmpeg DLLs are not beside the exe');
      lblStatus.Caption := 'ffmpeg DLL missing';
      FExit_Code := 2;
      exit;
    end;
  { The token is nil because a TForm is not a TCore_Object; removal matches on it. }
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
procedure TLivePushForm.AppException(Sender: TObject; E: Exception);
begin
  Log_Line('GUI exception: ' + E.ClassName + ': ' + E.Message);
  Write_Evidence;
  FExit_Code := 3;
  Application.Terminate;
end;

procedure TLivePushForm.FormDestroy(Sender: TObject);
begin
  FRun_Request := False;
  { Stop taking library diagnostics first: the hook appends to the log, and the
    log lock is one of the objects disposed below. }
  RemoveDoStatusHook(nil);
  { A worker still inside Push_Raster would free the pusher under its own feet;
    give it the frame period it needs to leave the loop. }
  while FWorker_Busy do
      TCompute.Sleep(10);
  timeEndPeriod(1);
  DisposeObject(FRasterLock);
  DisposeObject(FSnapLock);
  DisposeObject(FLogLock);
  FreeAndNil(FLog);
  Release_Preview_Surface;
  DisposeObject(FRaster);
end;

procedure TLivePushForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Write_Evidence;
end;

procedure TLivePushForm.FormResize(Sender: TObject);
begin
  { The preview is fitted on every paint, so a resize only has to ask for one
    more paint. }
  if (pbView <> nil) then
      pbView.Invalidate;
end;

procedure TLivePushForm.Read_Command_Line;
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
      else if SameText(S, '-keepalive') then
          FKeep_Alive := True
      else if SameText(S, '-noreconnect') then
        begin
          { Fail fast instead of retrying: the link error kills the worker, and in
            keep-alive mode the supervisor is what brings it back. The check box
            is cleared too, otherwise Start_Push would read the box back and the
            switch would silently do nothing - which is exactly what happened
            the first time this was measured. }
          FReconnect := False;
          chkReconnect.Checked := False;
        end
      else if SameText(S, '-codec:h265') then
        begin
          FCodec := AV_CODEC_ID_HEVC;
          cboCodec.ItemIndex := 1;
        end
      else if SameText(S, '-notone') then
        begin
          { Video only feed: no audio encoder, no audio stream in the container.
            Start_Push reads the check box back into FTone, so the field alone
            would be overwritten on the first start - the same trap the
            -noreconnect branch above documents. }
          FTone := False;
          chkTone.Checked := False;
        end;
    end;
end;

{ Start_Push reads the window once and hands the values to the worker, so the
  worker never touches a control. }
procedure TLivePushForm.Start_Push;
begin
  if FWorker_Busy then
      exit;
  FUrl := Trim(edtUrl.Text);
  if FUrl = '' then
    begin
      lblStatus.Caption := 'no server url';
      exit;
    end;
  FBitrate := Round(StrToFloatDef(edtRate.Text, 2500)) * 1000;
  if FBitrate < 200000 then
      FBitrate := 200000;
  if FBitrate > 20000000 then
      FBitrate := 20000000;
  if cboCodec.ItemIndex = 1 then
      FCodec := AV_CODEC_ID_HEVC
  else
      FCodec := AV_CODEC_ID_H264;
  FTone := chkTone.Checked;
  FReconnect := chkReconnect.Checked;

  FRun_Request := True;
  FWorker_Busy := True;
  FLive := True;
  FLast_Progress_Tick := GetTimeTick;
  btnPush.Caption := 'stop';
  lblStatus.Caption := 'connecting to ' + FUrl;
  Log_Line(Format('start push: %s (%s, %.1f Mbit/s)', [FUrl, Codec_Text, FBitrate / 1000000]));
  TCompute.RunM_NP(Run_Worker);
end;

procedure TLivePushForm.Stop_Push;
begin
  FLive := False;
  FRun_Request := False;
  btnPush.Caption := 'push';
end;

procedure TLivePushForm.btnPushClick(Sender: TObject);
begin
  if FWorker_Busy then
      Stop_Push
  else
      Start_Push;
end;

procedure TLivePushForm.Publish(const V: TPushView);
begin
  FSnapLock.Acquire;
  try
      FSnapshot := V;
  finally
      FSnapLock.Release;
  end;
end;

function TLivePushForm.Snapshot: TPushView;
begin
  FSnapLock.Acquire;
  try
      Result := FSnapshot;
  finally
      FSnapLock.Release;
  end;
end;

procedure TLivePushForm.Refresh_Labels(const V: TPushView);
begin
  lblState.Caption := V.State;
  lblEncoder.Caption := V.Encoder;
  lblLive.Caption := Format('%.1f s', [V.Live_Seconds]);
  lblFrames.Caption := Format('%d', [V.Frames_Pushed]);
  lblDrop.Caption := Format('%d', [V.Frames_Dropped]);
  lblKey.Caption := Format('%d', [V.Key_Frames]);
  lblAudio.Caption := Format('%d', [V.Audio_Packets]);
  lblNet.Caption := Format('%.0f kB/s   connect %d / retry %d / err %d',
    [V.KBps, V.Connect_Count, V.Reconnect_Count, V.Write_Errors]);
  if V.Last_Error <> '' then
      lblError.Caption := V.Last_Error
  else
      lblError.Caption := '-';
  if V.Running then
      lblStatus.Caption := Format('%s  %dx%d@%d  %.0f kbit/s',
        [V.State, C_Width, C_Height, C_FPS, FBitrate / 1000]);
  if V.Running then
      lblKBps.Caption := Format('%.0f kB/s', [V.KBps]);
end;

{ --------------------------------------------------------------- the worker }

procedure TLivePushForm.Run_Worker;
var
  P: TFFMPEG_Pusher;
  V: TPushView;
  Index: Int64;
  T0, Deadline: Int64;
  Frame_Ms: Int64;
  Tone: array of SmallInt;
  Samples, J: Integer;
  Phase, Step: Double;
begin
  V := Default(TPushView);
  P := nil;
  Index := 0;
  try
    try
      P := TFFMPEG_Pusher.Create(FUrl);
      P.Width := C_Width;
      P.Height := C_Height;
      P.FPS := C_FPS;
      P.Video_Bitrate := FBitrate;
      P.Video_Codec_ID := FCodec;
      { 'ultrafast' keeps one 720p frame inside the 40 ms slot on a machine that
        is also painting a preview; quality is not what this demo measures. }
      P.Video_Preset := 'ultrafast';
      P.Audio_Enabled := FTone;
      P.Audio_Rate := 44100;
      P.Audio_Channels := 2;
      P.Auto_Reconnect := FReconnect;
      P.IO_Timeout_MS := 10000;
      V.State := 'connecting';
      V.Running := True;
      Publish(V);

      if not P.Open then
        begin
          V.Running := False;
          V.State := 'failed';
          V.Last_Error := P.Last_Error;
          Publish(V);
          Log_Line('open failed: ' + P.Last_Error);
          exit;
        end;
      Log_Line(Format('opened: muxer %s, encoder %s, audio %s',
        [P.Muxer_Name, P.Encoder_Name, P.Audio_Encoder_Name]));

      if FTone then
        begin
          Samples := P.Audio_Rate div C_FPS;
          SetLength(Tone, Samples * 2);
          Phase := 0;
          Step := 2 * Pi * 1000 / P.Audio_Rate;
        end
      else
          Samples := 0;

      Frame_Ms := 1000 div C_FPS;
      T0 := GetTimeTick;
      while FRun_Request do
        begin
          FRasterLock.Acquire;
          try
              Build_Frame(FRaster, Index, (GetTimeTick - T0) / 1000);
              { The GL control asks for a paint, and the paint reads this very
                raster.  Nothing else is needed for the preview to update; the
                lock is released before the socket is touched. }
              FRaster.Update;
          finally
              FRasterLock.Release;
          end;

          if FTone then
            begin
              for J := 0 to Samples - 1 do
                begin
                  Tone[J * 2] := Round(Sin(Phase) * 2600);
                  Tone[J * 2 + 1] := Tone[J * 2];
                  Phase := Phase + Step;
                  if Phase > 2 * Pi then
                      Phase := Phase - 2 * Pi;
                end;
              P.Push_Audio_PCM(@Tone[0], Samples);
            end;

          P.Push_Raster(FRaster);
          Inc(Index);

          if (Index mod 5) = 0 then
            begin
              V.Running := True;
              V.State := FFMPEG_Pusher_State_Text(P.State);
              V.Encoder := P.Encoder_Name;
              V.Live_Seconds := P.Stats.Live_Seconds;
              V.Frames_Pushed := P.Stats.Frames_Pushed;
              V.Frames_Dropped := P.Stats.Frames_Dropped;
              V.Key_Frames := P.Stats.Key_Frames;
              V.Audio_Packets := P.Stats.Audio_Packets;
              V.KBps := P.Stats.Video_KBps;
              V.Connect_Count := P.Stats.Connect_Count;
              V.Reconnect_Count := P.Stats.Reconnect_Count;
              V.Write_Errors := P.Stats.Write_Errors;
              V.Last_Error := P.Stats.Last_Error;
              Publish(V);
            end;

          { Slot pacing: wait for the next boundary of a fixed 25 fps grid.  A
            slow frame therefore skips a slot instead of pushing two pictures
            into one, which is what the pusher would have to drop. }
          Deadline := T0 + (Index + 1) * Frame_Ms;
          while (FRun_Request) and (GetTimeTick < Deadline) do
              TCompute.Sleep(1);
        end;

      P.Close;
      V.Running := False;
      V.State := 'closed';
      V.Live_Seconds := P.Stats.Live_Seconds;
      V.Frames_Pushed := P.Stats.Frames_Pushed;
      V.Frames_Dropped := P.Stats.Frames_Dropped;
      V.Key_Frames := P.Stats.Key_Frames;
      V.Audio_Packets := P.Stats.Audio_Packets;
      V.KBps := 0;
      Publish(V);
      Log_Line('worker finished: ' + FFMPEG_Pusher_Stats_Text(P.Stats));
    except
      on E: Exception do
        begin
          V.Running := False;
          V.State := 'exception';
          V.Last_Error := E.ClassName + ': ' + E.Message;
          Publish(V);
          Log_Line('worker exception: ' + E.ClassName + ': ' + E.Message);
        end;
    end;
  finally
      if P <> nil then
          DisposeObject(P);
      FRun_Request := False;
      FWorker_Busy := False;
    end;
end;

{ A test pattern that answers four questions at a glance:
    - are the colours right (bars and a grey ramp),
    - is the stream moving (two bouncing markers and a sweep line),
    - which frame is on screen (index and wall clock),
    - what is being published (url, resolution, rate). }
procedure TLivePushForm.Build_Frame(R: TMRaster; const Index: Int64; const Elapsed: Double);
var
  W, H, I, BarW, X, Y: Integer;
  C: TRColor;
  S, Phase: Double;
  Txt: string;
begin
  W := R.Width;
  H := R.Height;
  R.FillRect(0, 0, W, H, Col(16, 18, 24));
  R.FillRect(0, 0, W, 64, Col(28, 34, 46));

  BarW := W div 8;
  for I := 0 to 7 do
    begin
      case I of
        0: C := Col(235, 235, 235);
        1: C := Col(235, 235, 16);
        2: C := Col(16, 235, 235);
        3: C := Col(16, 235, 16);
        4: C := Col(235, 16, 235);
        5: C := Col(235, 16, 16);
        6: C := Col(16, 16, 235);
      else
        C := Col(12, 12, 12);
      end;
      R.FillRect(I * BarW, H - 90, (I + 1) * BarW, H - 40, C);
    end;
  R.FillRect(0, H - 40, W, H, Col(8, 8, 12));

  for I := 0 to 15 do
    begin
      S := I / 15 * 255;
      R.FillRect(I * (W div 16), H - 130, (I + 1) * (W div 16), H - 95,
        Col(Round(S), Round(S), Round(S)));
    end;

  { Bouncing markers, kept below y = 200 so they never cross the text. }
  X := Round(Abs(Frac(Elapsed * 0.31) * 2 - 1) * (W - 160));
  Y := 210 + Round(Abs(Sin(Elapsed * 1.4)) * 90);
  R.FillRect(X, Y, X + 160, Y + 90, Col(240, 90, 40));
  X := Round(Abs(Frac(Elapsed * 0.53 + 0.5) * 2 - 1) * (W - 110));
  Y := 360 + Round(Abs(Cos(Elapsed * 0.9)) * 70);
  R.FillRect(X, Y, X + 110, Y + 110, Col(60, 150, 250));

  R.DrawText('Z.FFMPEG.Pusher  live push (Lazarus / FPC)', 24, 16, 28,
    Col(235, 240, 250));
  Txt := Format('%s   frame %d', [FormatDateTime('hh:nn:ss.zzz', Now), Index]);
  R.DrawText(Txt, 24, 96, 32, Col(255, 255, 255));
  Txt := Format('media %.3f s   %dx%d@%d   %s', [Elapsed, C_Width, C_Height, C_FPS,
    Codec_Text]);
  R.DrawText(Txt, 24, 146, 22, Col(180, 200, 230));
  R.DrawText(FUrl, 24, H - 32, 18, Col(220, 230, 245));

  Phase := Frac(Elapsed / 2);
  R.FillRect(Round(Phase * (W - 6)), 64, Round(Phase * (W - 6)) + 6, H - 130,
    Col(200, 210, 120));
end;

{ Copies the captured raster into the DIB section the paint box blits from.
  A top-down 32 bit DIB and a Z raster are both BGRA in memory, so this is a row
  copy with no colour conversion.  The intermediate is a Win32 DIB section on
  purpose: LCL's TBitmap.RawImage is not backed by memory until the bitmap has
  been through the canvas, and writing into it silently produced a black
  preview.  GDI memory DC + StretchBlt is the same path a video player uses. }
procedure TLivePushForm.Render_Preview;
var
  I: Integer;
  Src, Dst: PByte;
begin
  if (FCapBits = nil) or (FCapDC = 0) then
      exit;
  FRasterLock.Acquire;
  try
    for I := 0 to C_Height - 1 do
      begin
        Src := PByte(FRaster.ScanLine[I]);
        Dst := PByte(FCapBits) + PtrUInt(I) * PtrUInt(C_Width) * 4;
        Move(Src^, Dst^, C_Width * 4);
      end;
  finally
      FRasterLock.Release;
  end;
  if pbView <> nil then
      pbView.Invalidate;
end;

{ Aspect preserving blit of the DIB into the paint box. }
procedure TLivePushForm.pbViewPaint(Sender: TObject);
var
  W, H, DW, DH: Integer;
begin
  pbView.Canvas.Brush.Color := clBlack;
  pbView.Canvas.FillRect(pbView.ClientRect);
  if (FCapBits = nil) or (FCapDC = 0) then
      exit;
  W := pbView.ClientWidth;
  H := pbView.ClientHeight;
  if (W < 4) or (H < 4) then
      exit;
  if W * C_Height <= H * C_Width then
    begin
      DW := W;
      DH := Round(W * C_Height / C_Width);
    end
  else
    begin
      DH := H;
      DW := Round(H * C_Width / C_Height);
    end;
  { HALFTONE makes the downscale look like a picture instead of a decimated
    grid; COLORMATCHTOTARGET is not wanted, the canvas is already the target. }
  SetStretchBltMode(pbView.Canvas.Handle, HALFTONE);
  SetBrushOrgEx(pbView.Canvas.Handle, 0, 0, nil);
  StretchBlt(pbView.Canvas.Handle, (W - DW) div 2, (H - DH) div 2, DW, DH,
    FCapDC, 0, 0, C_Width, C_Height, SRCCOPY);
end;

procedure TLivePushForm.tmrUiTimer(Sender: TObject);
begin
  { Library diagnostics are queued from the worker thread and only delivered when
    the main thread pumps the queue.  Without this call nothing ever drains it:
    the log would stay silent and the queue would grow for the whole run. }
  CheckDoStatus;
  Flush_Log;
  { Keep the log on disk while the run is still going, not only at the end. }
  Flush_Log_To_File(False);
  Refresh_Labels(Snapshot);
  { The preview runs at 15 pictures per second: uploading a 720p frame every
    16 ms would compete with the capture loop for the raster lock and the
    encoder time, and nobody can see the difference on a monitor. }
  if (FLast_Paint = 0) or (GetTimeTick - FLast_Paint >= 66) then
    begin
      FLast_Paint := GetTimeTick;
      Render_Preview;
    end;
  Heartbeat;
  Supervise;
  if FAuto_Seconds > 0 then
      Auto_Tick;
end;

{ Appends whatever the worker has written since the last flush to
  <exe>_run.log.  The file is emptied once at start (see FormCreate) and then
  only appended, so a run that is killed - power loss, task manager, a crash deep
  inside libav - still leaves the log up to its last flush on disk.  Writing it
  once at exit was the old behaviour and it loses everything exactly when the log
  is most needed. }
procedure TLivePushForm.Flush_Log_To_File(const Force: Boolean);
var
  T: TStringList;
  I, Done: Integer;
  F: TextFile;
  P: string;
begin
  if not Force then
    begin
      if (FFile_Tick <> 0) and (GetTimeTick - FFile_Tick < C_File_Flush_MS) then
          exit;
    end;
  FFile_Tick := GetTimeTick;
  T := TStringList.Create;
  try
    FLogLock.Acquire;
    try
        Done := FLog.Count;
        for I := FFile_Drained to Done - 1 do
            T.Add(FLog[I]);
    finally
        FLogLock.Release;
    end;
    if (T.Count = 0) and (not Force) then
        exit;
    P := Artifact('_run.log');
    try
      AssignFile(F, P);
      {$I-}
      if FileExists(P) then
          Append(F)
      else
          Rewrite(F);
      {$I+}
      if IOResult = 0 then
        begin
          for I := 0 to T.Count - 1 do
              Writeln(F, T[I]);
          Flush(F);
          CloseFile(F);
          FFile_Drained := Done;
        end;
    except
      { A log that cannot be written must never take the push down. }
    end;
  finally
      FreeAndNil(T);
  end;
end;

{ One liveness line every ten seconds.  In an unattended run this is the
  difference between "the stream is fine" and "the process is alive but has not
  pushed a frame since Tuesday": the counters tell which. }
procedure TLivePushForm.Heartbeat;
var
  V: TPushView;
begin
  if (FHeartbeat_Tick <> 0) and (GetTimeTick - FHeartbeat_Tick < C_Heartbeat_MS) then
      exit;
  FHeartbeat_Tick := GetTimeTick;
  V := Snapshot;
  Log_Line(Format('heartbeat: %s, pushed %d, dropped %d, audio %d, connect %d, reconnect %d, err %d',
    [V.State, V.Frames_Pushed, V.Frames_Dropped, V.Audio_Packets,
    V.Connect_Count, V.Reconnect_Count, V.Write_Errors]));
end;

{ The unattended supervisor, called from the GUI timer.

  Two failures are being watched for, and they are not the same one:

    * the worker is gone (it exited after an exception, or after the pusher gave
      up) - restart it after a backoff;
    * the worker is alive but has not pushed a frame for ten seconds - it is
      stuck inside something, and only a fresh pusher will get the stream back,
      so ask it to stop and let the restart path above do the work on the next
      tick.  The stop request is not waited for on the GUI thread: a worker
      parked in a socket call must not be able to freeze the window. }
{ Library diagnostics (link errors, reconnect backoff, the timeline rebase after
  an outage) travel through the global status queue.  Folding them into the run
  log is what makes the log readable after a crash: the library's own words are
  in it, not only the demo's.  Called from the worker thread, so this must do
  nothing but append a line - Log_Line takes its own lock. }
procedure TLivePushForm.Status_Hook(Text_: SystemString; const ID: Integer);
begin
  Log_Line('lib: ' + string(Text_));
end;
procedure TLivePushForm.Supervise;
var
  V: TPushView;
  Delay_: Integer;
begin
  if (not FKeep_Alive) or (not FLive) then
      exit;

  if FWorker_Busy then
    begin
      V := Snapshot;
      { Progress means frames reaching the server. Push_Raster keeps counting
        while the link is down, so a growing frame counter says nothing about
        the stream being alive - measured: with the server killed and reconnect
        off, the counter climbed all the way to 1250 while state said failed. }
      if V.State = 'streaming' then
        begin
          if V.Frames_Pushed <> FLast_Frames then
            begin
              FLast_Frames := V.Frames_Pushed;
              FLast_Progress_Tick := GetTimeTick;
              FStall_Restarts := 0;
            end;
          exit;
        end;
      { Reconnecting: the library is already working on it with its own
        backoff. A restart here would fight it and reset the backoff to 500 ms
        on every attempt. }
      if V.State = 'reconnecting' then
          exit;
      { Failed, or a worker that never got a stream: nothing is going to bring
        it back from inside, so the supervisor has to. }
      if (FLast_Progress_Tick <> 0) and
        (GetTimeTick - FLast_Progress_Tick >= C_Stall_Restart_MS) then
        begin
          Inc(FStall_Restarts);
          Log_Line(Format('watchdog: %s for %d ms, restarting the worker (#%d)',
            [V.State, GetTimeTick - FLast_Progress_Tick, FStall_Restarts]));
          { Asked here, honoured by the worker within one frame period; the
            restart itself happens on a later tick when FWorker_Busy drops.
            A worker that does not drop is reported, not forced: a second
            thread over the same frame raster trades a torn second for a data
            race, and the library's IO deadline (6 s per write, 6 s per
            connect) is what makes a parked worker return. If both fail, an
            external process watchdog is the right answer. }
          FRun_Request := False;
          if FStall_Restarts > 1 then
              Log_Line('watchdog: worker still busy after the stop request, waiting for the IO deadline to fire');
          FNext_Restart_Tick := GetTimeTick + Cardinal(C_Supervisor_Delay_MS);
        end;
      exit;
    end;

  { The worker is not running.  Wait out the backoff, then start a new one. }
  if Int64(GetTimeTick) - Int64(FNext_Restart_Tick) < 0 then
      exit;
  Delay_ := C_Supervisor_Delay_MS shl Min(FSupervisor_Restarts, 4);
  if Delay_ > C_Supervisor_Max_Delay_MS then
      Delay_ := C_Supervisor_Max_Delay_MS;
  Inc(FSupervisor_Restarts);
  Restart_Worker(Format('supervisor restart #%d', [FSupervisor_Restarts]));
  FNext_Restart_Tick := GetTimeTick + Cardinal(Delay_);
end;

{ Starts a fresh worker without touching the button, and resets the stall
  measurement so the new worker gets its full grace period. }
procedure TLivePushForm.Restart_Worker(const Reason_: string);
begin
  Log_Line(Reason_ + ': starting a new worker');
  FLast_Frames := -1;
  FLast_Progress_Tick := GetTimeTick;
  Start_Push;
end;
procedure TLivePushForm.Write_Evidence;
var
  T: TStringList;
begin
  if FFiles_Done then
      exit;
  FFiles_Done := True;
  { One last paint so the captured window shows the final statistics rather
    than whatever was on screen 66 ms ago. }
  Render_Preview;
  Application.ProcessMessages;
  if not Save_Frame(Artifact('_frame.png')) then
      Log_Line('frame png write failed');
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

procedure TLivePushForm.Auto_Tick;
begin
  if FAuto_Done then
      exit;
  if FAuto_Start = 0 then
    begin
      FAuto_Start := GetTimeTick;
      Start_Push;
      exit;
    end;
  if (GetTimeTick - FAuto_Start >= DWord(FAuto_Seconds) * 1000) then
    begin
      FAuto_Done := True;
      Stop_Push;
      { Give the worker the frame period plus the trailer write. }
      while FWorker_Busy do
          TCompute.Sleep(20);
      Write_Evidence;
      { Terminate ends the message loop, which is what lets Application.Run
        return in the unattended path.  Close() alone destroyed the window but
        left the process running, so an automated run never finished. }
      Application.Terminate;
    end;
end;

end.