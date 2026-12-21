unit _FFMPEG_Host;

{
  SHARED LCL HOST FOR THE FFMPEG DEMO PORT
  ========================================

  Provenance
  ----------
  Delphi originals: _900_MotionDemo.Host.pas (FMX) and _901/_903 form units
  (VCL).  All five demos answer the same questions - what does this page draw,
  what does it measure, what does an unattended run leave behind - so the host
  is written once here and every demo's .lpr calls Run_Page.

  WHAT THE HOST OWNS
  ------------------
    * the window: one designed .lfm (_FFMPEG_Host.lfm) with a GL surface that
      covers the client area and a timer,
    * the command line: --auto, --frames, --ui-shot, --ui-log, --speed,
      --p0..--p2.  Anything else is left to the page, which reads ParamStr
      itself (the 904 media switches need page state),
    * the two presentation paths:
        live        the page renders into a TMRaster at the surface size and the
                    GL control presents that raster; mouse coordinates are the
                    page's own coordinates, so a hit test can never disagree
                    with what was drawn,
        automation  the page renders into the same kind of raster at the fixed
                    1600 x 900 authoring size, and the PNG and the run log are
                    written next to the executable,
    * the evidence files, named <exe>_... and written only in the exe folder.

  WHY A RASTER AND NOT THE GL INTERFACE DIRECTLY
  ----------------------------------------------
  These pages were tuned against the raster backend's integer glyph metrics.
  Drawing straight into OpenGL rounds glyph boxes differently, which shifts
  every label on a 1600 x 900 page.  Rendering into a raster and blitting that
  raster keeps the page pixel identical to what the Delphi original produced,
  and it keeps the automation frame and the live frame the same code path.

  THREADING
  ---------
  The host itself is single threaded and runs entirely on the GUI thread.  A
  page that needs a worker (the codec lab encodes on one) publishes its results
  and its page drains them from Tick, so the painter never reads a structure a
  worker is writing.

  EXIT
  ----
  The automation path hides the window, pumps one message and halts with the
  page's exit code.  Measured on this machine: 1.5 s between "PNG written" and
  process gone, three runs out of three.  Freeing the form first was measured
  too and hung the process, so it is not done.
}

{$MODE DELPHI}{$H+}

interface

uses
  SysUtils, Classes, Math, Graphics, Controls, Forms, ExtCtrls,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  Z.DrawEngine.LCL.OpenGL,
  _FFMPEG_Kit;

type
  TDemoHost = class;

  { The designed window.  Everything visible is declared in _FFMPEG_Host.lfm.
    The GL surface class is not on the Lazarus palette, so it is registered in
    the initialization of this unit before any .lfm is streamed. }
  TDemoPageForm = class(TForm)
    GLView: TDrawEngine_OpenGL;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure GLViewRender(Sender: TObject);
    procedure Timer1Timer(Sender: TObject);
    procedure GLViewMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure GLViewMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure GLViewMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure GLViewMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure AppException(Sender: TObject; E: Exception);
  private
    FHost: TDemoHost;
  public
    procedure Attach(AScene: TDemoScene);
    procedure Execute;
    property Host: TDemoHost read FHost;
  end;

  TDemoHost = class
  private
    FForm: TDemoPageForm;
    FView: TDrawEngine_OpenGL;
    FScene: TDemoScene;
    { One raster and one engine for the whole session, so engine owned caches
      inside a page stay valid across frames. }
    FRaster: TMRaster;
    FEng: TDrawEngine;
    { The raster output that draws text at the size the pages were authored
      against; see TPortRasterText in the kit. }
    FTextOut: TPortRasterText;
    FStatus: TStringList;
    FExitCode: Integer;
    FAutoMode: Boolean;
    FAutoFrames: Integer;
    FUiShot: string;
    FSpeed: Single;
    FParam: array [0 .. 2] of Single;
    FTime: Double;
    FFrameIndex: Integer;
    FViewActive: Boolean;
    FExitFilesDone: Boolean;
    { True once the report has been appended for this session, so the exit path
      does not append the same block a second time: an unattended run used to
      leave every line in <exe>_run.log twice. }
    FReport_Logged: Boolean;
    FLastTrace: string;
    procedure Ensure_Raster(const W, H: Integer);
    procedure Fill_Context(out Ctx: TDemoContext; const AW, AH: Integer;
      const ATime: Double; const AIndex, ACount: Integer; const ALive: Boolean);
    procedure Render_Into_Raster(const AW, AH: Integer);
    procedure Log_Status(const AText: string);
    procedure Log_Report;
  public
    constructor Create(AForm: TDemoPageForm; AView: TDrawEngine_OpenGL;
      AScene: TDemoScene);
    destructor Destroy; override;
    procedure Parse_Command_Line;
    function Uses_Automation: Boolean;
    function Run_Automation: Boolean;
    procedure Paint_Live;
    procedure Advance;
    procedure Write_Run_Log;
    procedure Write_Exit_Artifacts;
    { Renders the page at AWidth x AHeight and saves it; used by the host for
      the 'S' key and by a page that wants a still of itself. }
    function Save_Page(const AFileName: string;
      const AWidth, AHeight: Integer): Boolean;
    property ExitCode: Integer read FExitCode write FExitCode;
    property Scene: TDemoScene read FScene;
    property Speed: Single read FSpeed write FSpeed;
    property Time: Double read FTime write FTime;
  end;

{ Creates the window, attaches the page and runs it.  The .lpr of every demo
  calls this one procedure, so the automation contract cannot drift from demo to
  demo.  Returns process exit code; caller halts with it. }
function Run_Page(AScene: TDemoScene; const ATimerMs: Integer = 30): Integer;

implementation

{$R *.lfm}

{ ------------------------------- the form --------------------------------- }

procedure TDemoPageForm.FormCreate(Sender: TObject);
begin
  Position := poScreenCenter;
  KeyPreview := True;
  Application.OnException := AppException;
  if Timer1 <> nil then
      Timer1.Enabled := False;
  if GLView <> nil then
    begin
      { OnRender and the mouse verbs are not published on the presenter, so
        they are bound here instead of in the .lfm. }
      GLView.OnRender := GLViewRender;
      GLView.OnMouseMove := GLViewMouseMove;
      GLView.OnMouseDown := GLViewMouseDown;
      GLView.OnMouseUp := GLViewMouseUp;
      GLView.OnMouseWheel := GLViewMouseWheel;
      GLView.ClearColor := DEColor(0, 0, 0, 1);
      GLView.AutoClear := True;
    end;
end;

procedure TDemoPageForm.FormShow(Sender: TObject);
begin
  if GLView <> nil then
      GLView.InvalidateGL;
end;

procedure TDemoPageForm.FormDestroy(Sender: TObject);
begin
  if Timer1 <> nil then
      Timer1.Enabled := False;
  if FHost <> nil then
    begin
      FHost.Write_Exit_Artifacts;
      FreeAndNil(FHost);
    end;
end;

procedure TDemoPageForm.FormResize(Sender: TObject);
begin
  if GLView <> nil then
    begin
      { Tell the page before asking for the paint: a click that arrives between
        the resize and the repaint is hit tested against whatever rectangles the
        page last computed, and those are the old size's. }
      if (FHost <> nil) and (FHost.Scene <> nil) then
          FHost.Scene.SetSurface(GLView.ClientWidth, GLView.ClientHeight);
      GLView.InvalidateGL;
    end;
end;

procedure TDemoPageForm.GLViewRender(Sender: TObject);
begin
  if FHost <> nil then
      FHost.Paint_Live;
end;

procedure TDemoPageForm.Timer1Timer(Sender: TObject);
begin
  if FHost = nil then
      Exit;
  FHost.Advance;
  if FHost.Scene <> nil then
      FHost.Scene.Tick;
  GLView.InvalidateGL;
end;

procedure TDemoPageForm.GLViewMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
begin
  if (FHost = nil) or (FHost.Scene = nil) then
      Exit;
  if FHost.Scene.MouseMove(X, Y) then
    begin
      FHost.Scene.LogUi(Format('move %d,%d', [X, Y]));
      GLView.InvalidateGL;
    end;
end;

procedure TDemoPageForm.GLViewMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if (FHost = nil) or (FHost.Scene = nil) then
      Exit;
  if Button <> mbLeft then
      Exit;
  FHost.Scene.LogUi(Format('down %d,%d', [X, Y]));
  if FHost.Scene.MouseDown(X, Y) then
      GLView.InvalidateGL;
end;

procedure TDemoPageForm.GLViewMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if (FHost = nil) or (FHost.Scene = nil) then
      Exit;
  FHost.Scene.LogUi(Format('up %d,%d', [X, Y]));
  if FHost.Scene.MouseUp(X, Y) then
      GLView.InvalidateGL;
end;

procedure TDemoPageForm.GLViewMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Handled := True;
  if (FHost = nil) or (FHost.Scene = nil) then
      Exit;
  FHost.Scene.LogUi(Format('wheel %d,%d %d', [MousePos.X, MousePos.Y, WheelDelta]));
  if FHost.Scene.MouseWheelAt(MousePos.X, MousePos.Y, WheelDelta) then
      GLView.InvalidateGL;
end;

procedure TDemoPageForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (FHost = nil) or (FHost.Scene = nil) then
      Exit;
  FHost.Scene.LogUi(Format('key %d', [Key]));
  { Only the keys the page actually took are consumed.  Clearing Key for every
    press swallowed Alt+F4 and Tab, so the window could not be closed with the
    keyboard at all - measured in a live session, where Alt+F4 arrived as key 18
    then 115, the page declined both, and the key was zeroed anyway. }
  if FHost.Scene.KeyDown(Key) then
    begin
      GLView.InvalidateGL;
      Key := 0;
    end
  else if Key = vkF4 then
    begin
      { Alt+F4 reaches this handler as a translated key (VK_MENU, then VK_F4) and
        never as WM_SYSCOMMAND, so the window manager is never asked to close:
        the one keyboard shortcut every Windows user tries did nothing at all,
        which was measured - the process stayed up until a WM_CLOSE was posted by
        hand.  Close on F4 when the page has no use for it. }
      Close;
      Exit;
    end;
  { 'S' asks for a file rather than a repaint: the page as it stands, written by
    the renderer that drew it. }
  if FHost.Scene.TakeSaveRequest then
      FHost.Save_Page(ArtifactPath('_screen.png'), DEMO_WIDTH, DEMO_HEIGHT);
end;

procedure TDemoPageForm.AppException(Sender: TObject; E: Exception);
begin
  { An escaped exception is fatal for an unattended run: record it where the
    harness looks and leave, instead of showing a modal dialog nobody can
    close. }
  if FHost <> nil then
    begin
      FHost.Write_Run_Log;
      FHost.Write_Exit_Artifacts;
    end;
  Halt(3);
end;

procedure TDemoPageForm.Attach(AScene: TDemoScene);
begin
  if FHost <> nil then
      FreeAndNil(FHost);
  FHost := TDemoHost.Create(Self, GLView, AScene);
  if (AScene <> nil) and (AScene.Meta.Title <> '') then
      Caption := AScene.Meta.Title;
end;

procedure TDemoPageForm.Execute;
begin
  if FHost = nil then
      Exit;
  FHost.Parse_Command_Line;
  if FHost.Uses_Automation then
    begin
      if FHost.Scene <> nil then
          FHost.Scene.SetAutoMode(True);
      FHost.Run_Automation;
      { Measured: Halt straight from an automation path with a live GL window
        needs the window hidden and one message pumped first, otherwise the
        process can sit on finalization.  Freeing the form is worse - measured
        hang - so only Hide is used. }
      Hide;
      Application.ProcessMessages;
      Halt(FHost.ExitCode);
    end;
  Show;
  if Timer1 <> nil then
      Timer1.Enabled := True;
  Application.ProcessMessages;
  Application.Run;
  Halt(FHost.ExitCode);
end;

function Run_Page(AScene: TDemoScene; const ATimerMs: Integer): Integer;
var
  F: TDemoPageForm;
begin
  Result := 1;
  { Application.Initialize must run before the first control is streamed: with
    it missing, the widgetset has no window class yet and CreateForm fails with
    Win32 error 1407 ("window class not found").  Measuring it once was enough;
    every demo now goes through this call. }
  Application.Initialize;
  Application.Scaled := True;
  try
    Application.CreateForm(TDemoPageForm, F);
  except
    { A streaming fault would otherwise open a modal error box that an
      unattended run can never dismiss, which looks exactly like a hang.  It is
      written down instead, next to the exe, so the reason survives the exit. }
    on E: Exception do
      begin
        try
          with TStringList.Create do
            try
              Add('form streaming failed');
              Add('class=' + E.ClassName);
              Add('message=' + E.Message);
              SaveToFile(ArtifactPath('_fatal.log'));
            finally
              Free;
            end;
        except
        end;
        Halt(4);
        Exit;
      end;
  end;
  if ATimerMs > 0 then
      F.Timer1.Interval := ATimerMs;
  F.Attach(AScene);
  F.Execute;
  if F.Host <> nil then
      Result := F.Host.ExitCode;
end;

{ -------------------------------- the host -------------------------------- }

constructor TDemoHost.Create(AForm: TDemoPageForm; AView: TDrawEngine_OpenGL;
  AScene: TDemoScene);
var
  I: Integer;
begin
  inherited Create;
  FForm := AForm;
  FView := AView;
  FScene := AScene;
  FStatus := TStringList.Create;
  FSpeed := 1.0;
  FAutoFrames := 4;
  FExitCode := 0;
  FTime := 0;
  FFrameIndex := 0;
  FViewActive := False;
  FRaster := TMRaster.Create;
  FEng := TDrawEngine.Create;
  FEng.ViewOptions := [];
  FTextOut := TPortRasterText.Create;
  for I := 0 to 2 do
    if (AScene <> nil) and (I < AScene.LiveParamCount) then
        FParam[I] := AScene.LiveParams[I].Default;
end;

destructor TDemoHost.Destroy;
begin
  DisposeObject(FRaster);
  DisposeObject(FEng);
  DisposeObject(FTextOut);
  FStatus.Free;
  inherited Destroy;
end;

procedure TDemoHost.Log_Status(const AText: string);
begin
  FStatus.Add(AText);
end;

procedure TDemoHost.Log_Report;
begin
  if FScene = nil then
      Exit;
  { The page writes into the host's list, so the page never learns a path and
    every demo keeps one log format. }
  FScene.Report(FStatus);
end;

procedure TDemoHost.Ensure_Raster(const W, H: Integer);
begin
  if (W < 2) or (H < 2) then
      Exit;
  if (FRaster.Width <> W) or (FRaster.Height <> H) then
    begin
      FRaster.SetSize(W, H, RColor(0, 0, 0));
      { The scaled output is bound to the raster memory, so it has to be rebound
        after every resize, and it must be the engine's active interface before
        the first draw command is queued. }
      FTextOut.SetWorkMemory(FRaster);
      FEng.DrawInterface := FTextOut;
      FEng.SetSize;
      FEng.ViewOptions := [];
    end;
end;

procedure TDemoHost.Fill_Context(out Ctx: TDemoContext; const AW, AH: Integer;
  const ATime: Double; const AIndex, ACount: Integer; const ALive: Boolean);
begin
  Ctx.Width := AW;
  Ctx.Height := AH;
  Ctx.Time := ATime;
  Ctx.SceneIndex := AIndex;
  Ctx.SceneCount := ACount;
  Ctx.LiveParam[0] := FParam[0];
  Ctx.LiveParam[1] := FParam[1];
  Ctx.LiveParam[2] := FParam[2];
  Ctx.LiveActive := ALive;
end;

procedure TDemoHost.Render_Into_Raster(const AW, AH: Integer);
var
  Ctx: TDemoContext;
begin
  if FScene = nil then
      Exit;
  Ensure_Raster(AW, AH);
  if (FRaster.Width <> AW) or (FRaster.Height <> AH) then
      Exit;
  { Clear with the page background first: without it a shrinking repaint would
    leave the previous, larger frame's edges visible. }
  FEng.FillBox(RectV2(-2, -2, AW + 2, AH + 2), BgColor);
  Fill_Context(Ctx, AW, AH, FTime, FFrameIndex, FAutoFrames, not FAutoMode);
  FScene.Render(FEng, Ctx);
  FEng.Flush;
end;

procedure TDemoHost.Paint_Live;
var
  W, H: Integer;
begin
  if (FView = nil) or (FScene = nil) then
      Exit;
  W := FView.ClientWidth;
  H := FView.ClientHeight;
  if (W < 2) or (H < 2) then
      Exit;
  { The page is authored in device pixels, so it is rendered at the surface
    size and presented 1:1; that is what makes the mouse coordinates the page
    uses the same coordinates the pointer has. }
  Render_Into_Raster(W, H);
  { The GL backend caches uploaded tiles per raster instance; the raster is
    rewritten on every paint, so the cache must be dropped first. }
  FView.GLInterface.Invalidate_Texture(FRaster);
  FView.Engine.DrawPicture(FRaster, RectV2(0, 0, W, H), RectV2(0, 0, W, H), 1);
  FViewActive := True;
end;

procedure TDemoHost.Advance;
begin
  FTime := FTime + 0.033 * FSpeed;
  FFrameIndex := Trunc(FTime / PHASE_PERIOD);
end;

function TDemoHost.Save_Page(const AFileName: string;
  const AWidth, AHeight: Integer): Boolean;
var
  Saved: Double;
begin
  Result := False;
  if FScene = nil then
      Exit;
  Saved := FTime;
  { A still of the page must not depend on where the clock happens to be when
    the key is pressed. }
  FTime := PHASE_PERIOD;
  try
    Render_Into_Raster(AWidth, AHeight);
    Result := SaveRasterPNG(FRaster, AFileName);
  finally
    FTime := Saved;
  end;
  if FScene <> nil then
    begin
      if Result then
          FScene.LogUi('saved ' + ExtractFileName(AFileName))
      else
          FScene.LogUi('save failed ' + ExtractFileName(AFileName));
    end;
end;

{ --------------------------- command line -------------------------------- }

procedure TDemoHost.Parse_Command_Line;
var
  I, P, ParamIndex: Integer;
  S, Value: string;
  V: Single;

  { Reads "--key=value" or "--key value" and advances I past a separate value.
    A while loop, because FPC forbids changing a for-loop counter.

    A token that begins with '-' is another switch, not a value: without this
    rule `--ui-shot --p0=16` saved the still into a file literally named
    "--p0=16" and swallowed the parameter with it. }
  function Take_Value(out AValue: string): Boolean;
  begin
    Result := True;
    P := Pos('=', S);
    if P > 0 then
        AValue := Copy(S, P + 1, MaxInt)
    else if (I < ParamCount) and (ParamStr(I + 1) <> '') and
      (ParamStr(I + 1)[1] <> '-') then
      begin
        Inc(I);
        AValue := ParamStr(I);
      end
    else
        AValue := '';
  end;

begin
  I := 1;
  while I <= ParamCount do
    begin
      S := ParamStr(I);
      if SameText(S, '--auto') then
          FAutoMode := True
      else if SameText(S, '--ui-log') then
        begin
          if FScene <> nil then
              FScene.UiLogEnabled := True;
        end
      else if Copy(S, 1, 9) = '--ui-shot' then
        begin
          { A still is always produced; a value only says where.  An empty
            value means <exe>_screen.png next to the executable. }
          Take_Value(Value);
          if Value = '' then
              FUiShot := ArtifactPath('_screen.png')
          else if ExtractFileDrive(Value) = '' then
              FUiShot := ExeFolder + Value
          else
              FUiShot := Value;
        end
      else if Copy(S, 1, 7) = '--frame' then
        begin
          Take_Value(Value);
          FAutoFrames := EnsureRange(StrToIntDef(Value, 4), 1, 999);
        end
      else if Copy(S, 1, 7) = '--speed' then
        begin
          Take_Value(Value);
          if TryStrToFloat(Value, V) then
              FSpeed := EnsureRange(V, 0.2, 2.0);
        end
      else if (Copy(S, 1, 4) = '--p0') or (Copy(S, 1, 4) = '--p1') or
        (Copy(S, 1, 4) = '--p2') then
        begin
          Take_Value(Value);
          if TryStrToFloat(Value, V) then
            begin
              ParamIndex := Ord(S[4]) - Ord('0');
              if (FScene <> nil) and (ParamIndex >= 0) and
                (ParamIndex < FScene.LiveParamCount) then
                  FParam[ParamIndex] := EnsureRange(V,
                    FScene.LiveParams[ParamIndex].Min,
                    FScene.LiveParams[ParamIndex].Max);
            end;
        end;
      Inc(I);
    end;
  Log_Status(Format('host:cli auto=%s frames=%d ui=%s speed=%.2f',
    [BoolToStr(FAutoMode, True), FAutoFrames, ExtractFileName(FUiShot), FSpeed]));
end;

function TDemoHost.Uses_Automation: Boolean;
begin
  Result := FAutoMode or (FUiShot <> '');
end;

function TDemoHost.Run_Automation: Boolean;
var
  I, Phase: Integer;
  FileName: string;
  T0: Int64;
begin
  Result := Uses_Automation;
  if not Result then
      Exit;
  FStatus.Clear;
  T0 := Now_MS;
  Log_Status('exe=' + ExtractFileName(ParamStr(0)));
  Log_Status(Format('param0=%.3f param1=%.3f param2=%.3f',
    [FParam[0], FParam[1], FParam[2]]));
  if FScene <> nil then
    begin
      Log_Status('scene=' + FScene.Meta.FileBase);
      Log_Status('title=' + FScene.Meta.Title);
    end;
  try
    if FUiShot <> '' then
      begin
        { A single still of the page, through the same render path as the
          capture frames, so it cannot differ from them. }
        FTime := PHASE_PERIOD;
        FFrameIndex := 1;
        Render_Into_Raster(DEMO_WIDTH, DEMO_HEIGHT);
        if SaveRasterPNG(FRaster, FUiShot) then
            Log_Status(Format('screen=%s bytes=%d',
              [ExtractFileName(FUiShot), FileBytes(FUiShot)]))
        else
          begin
            FExitCode := 1;
            Log_Status('screen_missing=' + FUiShot);
          end;
        Log_Report;
        FReport_Logged := True;
        Log_Status(Format('auto_complete frames=%d exit=%d', [1, FExitCode]));
        Write_Run_Log;
        Exit;
      end;

    for I := 0 to FAutoFrames - 1 do
      begin
        FFrameIndex := I + 1;
        { Fixed capture times: frame N is the same phase in every run. }
        FTime := PHASE_PERIOD * (I + 1);
        Render_Into_Raster(DEMO_WIDTH, DEMO_HEIGHT);
        FileName := ArtifactPath(Format('_frame_%.2d.png', [I]));
        if SaveRasterPNG(FRaster, FileName) then
          begin
            Phase := Trunc(FTime / PHASE_PERIOD);
            if (FScene <> nil) and (FScene.PhaseCount > 0) then
                Phase := Phase mod FScene.PhaseCount;
            Log_Status(Format('frame=%.2d phase=%d file=%s bytes=%d',
              [I, Phase, ExtractFileName(FileName), FileBytes(FileName)]));
          end
        else
          begin
            FExitCode := 1;
            Log_Status(Format('frame_%.2d missing after save: %s',
              [I, ExtractFileName(FileName)]));
          end;
      end;
    { The page states what it measured; this is what makes a run verifiable
      instead of merely pretty. }
    Log_Report;
    FReport_Logged := True;
    Log_Status(Format('render_ms=%d', [Now_MS - T0]));
    Log_Status(Format('auto_complete frames=%d exit=%d', [FAutoFrames, FExitCode]));
  except
    on E: Exception do
      begin
        FExitCode := 1;
        Log_Status('exception=' + E.ClassName + ': ' + E.Message);
        Log_Status(Format('auto_complete frames=%d exit=%d',
          [FAutoFrames, FExitCode]));
      end;
  end;
  Write_Run_Log;
end;

procedure TDemoHost.Write_Run_Log;
begin
  { One file, written once, at the end of the session.  Both an unattended run
    and a window closed by hand land here, so the two leave the same account. }
  if FStatus.Count = 0 then
      Log_Status(Format('auto_complete frames=%d exit=%d',
        [FAutoFrames, FExitCode]));
  try
    FStatus.SaveToFile(ArtifactPath('_run.log'));
  except
    { A demo must never die because its own log is read only. }
  end;
end;

procedure TDemoHost.Write_Exit_Artifacts;
var
  Shot: TMRaster;
begin
  if FExitFilesDone then
      Exit;
  FExitFilesDone := True;
  { A window closed by hand has to leave the measurements behind.  Measured on
    a live run: the exit log held the command line and nothing else, because
    only the automation path ever asked the page for its report. }
  if not FReport_Logged then
    begin
      Log_Status('exe=' + ExtractFileName(ParamStr(0)));
      if FScene <> nil then
        begin
          Log_Status('scene=' + FScene.Meta.FileBase);
          Log_Status('title=' + FScene.Meta.Title);
        end;
      Log_Report;
      FReport_Logged := True;
    end;
  Write_Run_Log;
  { The page as the user left it, captured from the GL surface while it still
    has pixels.  A run that never showed a window falls back to a fresh render
    at the authoring size, so the artifact always exists. }
  Shot := TMRaster.Create;
  try
    if FViewActive and (FView.Width > 2) and (FView.Height > 2) and
      FView.CaptureToRaster(Shot, True) then
      begin
        if SaveRasterPNG(Shot, ArtifactPath('_screen.png')) then
            Log_Status('exit_screen=' + IntToStr(FileBytes(ArtifactPath('_screen.png'))))
        else
            Log_Status('exit_screen_write_failed');
      end
    else
      begin
        if Save_Page(ArtifactPath('_screen.png'), DEMO_WIDTH, DEMO_HEIGHT) then
            Log_Status('exit_screen=rendered')
        else
            Log_Status('exit_screen_failed');
      end;
  finally
    DisposeObject(Shot);
  end;
  Write_Run_Log;
end;

initialization
  { The GL surface class is not on the Lazarus palette, so it must be in the
    class registry before the .lfm is streamed, otherwise the form loader
    cannot resolve "object GLView: TDrawEngine_OpenGL".
    "Classes." is spelled out because the Windows unit also exports a
    RegisterClass for window classes and would shadow the RTL one here. }
  if Classes.GetClass('TDrawEngine_OpenGL') = nil then
      Classes.RegisterClass(TDrawEngine_OpenGL);

end.
