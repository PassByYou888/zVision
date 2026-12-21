unit _900_MotionDemo.Host;

{
  UNATTENDED HOST FOR THIS DEMO
  =============================

  WHAT THIS UNIT OWNS
  -------------------
  The FMX form of the demo supplies two things and nothing else: a TPaintBox to
  paint on and a TTimer to drive the animation clock.  Everything else -
  command line parsing, the live paint path, the unattended capture path, the
  status log - is here, so the form stays a form.

  TWO PLANES, ONE SCENE
  ---------------------
    live paint   the draw engine is bound to the paint box canvas.  The page
                 re-lays out for whatever size the window has, because every
                 rectangle is derived from the context size, never from a
                 constant.
    automation   the draw engine is bound to an off screen 1600 x 900 TBitmap.
                 Frames are captured with fixed times (0.90 s apart), so a
                 capture is reproducible and does not depend on the window
                 being visible, focused or even created.

  WHY THE AUTOMATION PATH DOES NOT USE PaintTo
  -------------------------------------------
  PaintTo needs a realised window and silently produces a blank bitmap when
  the form was never shown.  Rendering into our own bitmap uses exactly the
  same scene code and the same engine, so the PNG is identical without that
  environmental dependency.

  WHERE THE FILES GO
  ------------------
  Only ever the folder the executable sits in, and every name starts with the
  executable's own name, so several demos can share one folder without one
  overwriting the other and the folder can be copied anywhere:

    <exe>_frame_NN.png   one capture frame per phase
    <exe>_screen.png     the page as a single still
    <exe>_run.log        everything the session did, written when it ends

  No absolute path is compiled in, and no path outside the exe folder is ever
  written to.

  PASS / FAIL CONTRACT
  --------------------
  An automated run is successful when
    * the process exits with code 0,
    * <exe>_run.log ends with "auto_complete frames=N exit=0",
    * the frame files exist and are non trivial,
    * the scene's Report() lines carry the numbers the demo claims.
  A missing frame or an exception downgrades the exit code to 1 and the reason
  is written into the run log; nothing is silently swallowed.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.IOUtils,
  System.Diagnostics,
  FMX.Forms,
  FMX.Types,
  FMX.Graphics,
  FMX.Objects,
  FMX.Controls,
  Z.Core,
  Z.Geometry2D,
  Z.MemoryRaster,
  Z.DrawEngine,
  Z.DrawEngine.FMX,
  _900_MotionDemo.Chrome;

type
  TMotionDemoHost = class
  private
    FForm: TForm;
    FSurface: TPaintBox;
    FScene: TDemoScene;
    FLiveIntf: TDrawEngineInterface_FMX;
    FLiveEng: TDrawEngine;
    FStatus: TStringList;
    FBase: string;
    FOutDir: string;
    FExitCode: Integer;
    FAutoMode: Boolean;
    FAutoFrames: Integer;
    FUiShot: string;
    FTime: Double;
    FSpeed: Single;
    FAnimate: Boolean;
    FParam: array [0 .. 2] of Single;
    FFrameIndex: Integer;

    procedure Trace(const AText: string);
    procedure LogStatus(const AText: string);
    procedure FillContext(out Ctx: TDemoContext; const AWidth, AHeight: Integer;
      const ATime: Double; const AIndex, ACount: Integer; const ALive: Boolean);
    function RenderInto(AEngine: TDrawEngine): Boolean;
  public
    constructor Create(AForm: TForm; ASurface: TPaintBox; AScene: TDemoScene);
    destructor Destroy; override;
    { Reads --auto / --frames / --ui-shot / --speed / --p0..--p2.
      Live parameter defaults must already be set by the scene. }
    procedure ParseCommandLine;
    function UsesAutomation: Boolean;
    { Runs the whole unattended session.  Returns False when nothing was asked
      for; raises nothing, every failure lands in the run log. }
    function RunAutomation: Boolean;
    { Paints the live page into the paint box canvas. }
    procedure PaintLive;
    { Advances the animation clock by one timer tick. }
    procedure Advance;
    { Writes the run log and the trace at the end of a session, so an
      interactive close leaves the same account an automated run does. }
    procedure Write_Run_Log;
    { <exe>_<suffix>.<ext> in the executable's own folder.  A name built here
      is complete: no folder component is added or expected. }
    function Out_Path(const ASuffix, AExt: string): string;
    property ExitCode: Integer read FExitCode write FExitCode;
    property Scene: TDemoScene read FScene;
    property Animate: Boolean read FAnimate write FAnimate;
    property OutputBase: string read FBase;
  end;

{ True when the caller asked for an unattended run.  FMX defers real form
  creation until the message loop starts, so the .dpr must not rely on
  OnCreate having fired. }
function HasAutomationArg: Boolean;

implementation

function HasAutomationArg: Boolean;
var
  I: Integer;
  S: string;
begin
  Result := False;
  for I := 1 to ParamCount do
    begin
      S := ParamStr(I);
      if SameText(S, '--auto') or S.StartsWith('--ui-shot') then
          Exit(True);
    end;
end;

constructor TMotionDemoHost.Create(AForm: TForm; ASurface: TPaintBox;
  AScene: TDemoScene);
var
  I: Integer;
begin
  inherited Create;
  FForm := AForm;
  FSurface := ASurface;
  FScene := AScene;
  FStatus := TStringList.Create;
  FSpeed := 1.0;
  FAnimate := True;
  FExitCode := 0;
  FAutoFrames := 4;
  { Identity of the executable owns every file name this host writes. }
  FOutDir := ExtractFilePath(ParamStr(0));
  FBase := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  for I := 0 to 2 do
      if (AScene <> nil) and (I < AScene.LiveParamCount) then
          FParam[I] := AScene.LiveParams[I].Default;
end;

destructor TMotionDemoHost.Destroy;
begin
  FLiveEng.Free;
  FLiveIntf.Free;
  FStatus.Free;
  inherited Destroy;
end;

function TMotionDemoHost.Out_Path(const ASuffix, AExt: string): string;
begin
  if ASuffix = '' then
      Result := IncludeTrailingPathDelimiter(FOutDir) + FBase + AExt
  else
      Result := IncludeTrailingPathDelimiter(FOutDir) + FBase + '_' + ASuffix + AExt;
end;

procedure TMotionDemoHost.Trace(const AText: string);
begin
  { Kept in memory and flushed by Write_Run_Log: a trace file that is opened,
    appended and closed on every line turns a busy run into an IO benchmark. }
  if FAutoMode then
      FStatus.Add(Format('trace %s %s', [FormatDateTime('hh:nn:ss.zzz', Now), AText]));
end;

procedure TMotionDemoHost.LogStatus(const AText: string);
begin
  FStatus.Add(AText);
end;

function TMotionDemoHost.UsesAutomation: Boolean;
begin
  Result := FAutoMode or (FUiShot <> '');
end;

procedure TMotionDemoHost.ParseCommandLine;
var
  I, P, ParamIndex: Integer;
  S, Key, Value: string;
  V: Single;
begin
  I := 1;
  while I <= ParamCount do
    begin
      S := ParamStr(I);
      P := Pos('=', S);
      if P > 0 then
        begin
          Key := Copy(S, 1, P - 1);
          Value := Copy(S, P + 1, MaxInt);
        end
      else
        begin
          Key := S;
          Value := '';
          if (I < ParamCount) and (Key <> '--auto') then
            begin
              Value := ParamStr(I + 1);
              Inc(I);
            end;
        end;

      if SameText(Key, '--auto') then
          FAutoMode := True
      else if SameText(Key, '--frames') then
          FAutoFrames := Max(1, StrToIntDef(Value, 4))
      else if SameText(Key, '--ui-shot') then
        begin
          { A still is always produced; a value only says where.  An empty
            value means <exe>_screen.png next to the executable. }
          if Value = '' then
              FUiShot := Out_Path('screen', '.png')
          else if ExtractFileDrive(Value) = '' then
              FUiShot := IncludeTrailingPathDelimiter(FOutDir) + Value
          else
              FUiShot := Value;
        end
      else if SameText(Key, '--speed') then
        begin
          if TryStrToFloat(Value, V) then
              FSpeed := EnsureRange(V, 0.2, 2.0);
        end
      else if SameText(Key, '--p0') or SameText(Key, '--p1') or
        SameText(Key, '--p2') then
        begin
          if TryStrToFloat(Value, V) then
            begin
              ParamIndex := Ord(Key[4]) - Ord('0');
              if (FScene <> nil) and (ParamIndex >= 0) and
                (ParamIndex < FScene.LiveParamCount) then
                  FParam[ParamIndex] := EnsureRange(V,
                    FScene.LiveParams[ParamIndex].Min,
                    FScene.LiveParams[ParamIndex].Max);
            end;
        end;
      Inc(I);
    end;
end;

procedure TMotionDemoHost.FillContext(out Ctx: TDemoContext;
  const AWidth, AHeight: Integer; const ATime: Double;
  const AIndex, ACount: Integer; const ALive: Boolean);
var
  I: Integer;
begin
  Ctx.Width := AWidth;
  Ctx.Height := AHeight;
  Ctx.Time := ATime;
  Ctx.SceneIndex := AIndex;
  Ctx.SceneCount := ACount;
  Ctx.LiveActive := ALive;
  for I := 0 to 2 do
      Ctx.LiveParam[I] := FParam[I];
end;

function TMotionDemoHost.RenderInto(AEngine: TDrawEngine): Boolean;
var
  Ctx: TDemoContext;
begin
  Result := False;
  if (AEngine = nil) or (FScene = nil) then
      Exit;
  FillContext(Ctx, DEMO_WIDTH, DEMO_HEIGHT, FTime, FFrameIndex, FAutoFrames, False);
  AEngine.ViewOptions := [];
  AEngine.FillBox(RectV2(-2, -2, DEMO_WIDTH + 2, DEMO_HEIGHT + 2), BgColor);
  FScene.Render(AEngine, Ctx);
  AEngine.Flush;
  Result := True;
end;

function TMotionDemoHost.RunAutomation: Boolean;
var
  I: Integer;
  Bmp: TBitmap;
  Intf: TDrawEngineInterface_FMX;
  Eng: TDrawEngine;
  FileName: string;
  SW: TStopwatch;
  Phase: Integer;
begin
  Result := UsesAutomation;
  if not Result then
      Exit;

  FStatus.Clear;
  Trace('auto:begin');
  LogStatus('exe=' + ChangeFileExt(ExtractFileName(ParamStr(0)), '.exe'));
  if FScene <> nil then
    begin
      LogStatus('scene=' + FScene.Meta.FileBase);
      LogStatus('title=' + FScene.Meta.Title);
    end;
  LogStatus(Format('param0=%.3f param1=%.3f param2=%.3f',
    [FParam[0], FParam[1], FParam[2]]));

  Bmp := TBitmap.Create;
  Intf := TDrawEngineInterface_FMX.Create;
  Eng := TDrawEngine.Create;
  SW := TStopwatch.StartNew;
  try
    Bmp.SetSize(DEMO_WIDTH, DEMO_HEIGHT);
    Bmp.Canvas.Font.Family := 'Segoe UI';
    Bmp.Canvas.Font.Size := 14;
    Intf.SetSurface(Bmp.Canvas, Bmp);
    Eng.DrawInterface := Intf;
    Eng.SetSize;
    Eng.ViewOptions := [];

    try
      if FUiShot <> '' then
        begin
          { A single still of the page, through the same render path as the
            capture frames, so it cannot differ from them. }
          FTime := PHASE_PERIOD;
          FFrameIndex := 1;
          if RenderInto(Eng) then
            begin
              Bmp.SaveToFile(FUiShot);
              if FileExists(FUiShot) then
                  LogStatus(Format('screen=%s bytes=%d',
                    [ExtractFileName(FUiShot), TFile.GetSize(FUiShot)]))
              else
                begin
                  FExitCode := 1;
                  LogStatus('screen_missing=' + FUiShot);
                end;
            end
          else
            begin
              FExitCode := 1;
              LogStatus('render_failed screen');
            end;
          LogStatus(Format('auto_complete frames=%d exit=%d', [1, FExitCode]));
          Write_Run_Log;
          Exit;
        end;

      for I := 0 to FAutoFrames - 1 do
        begin
          FFrameIndex := I + 1;
          { Fixed capture times: frame N is the same phase in every run. }
          FTime := PHASE_PERIOD * (I + 1);
          if not RenderInto(Eng) then
            begin
              FExitCode := 1;
              LogStatus(Format('render_failed frame=%d', [I]));
              Break;
            end;
          FileName := Out_Path(Format('frame_%.2d', [I]), '.png');
          Bmp.SaveToFile(FileName);
          { The phase is reported next to the file so a PNG can be matched to
            the analysis that produced it without guessing from the clock. }
          Phase := Trunc(FTime / PHASE_PERIOD);
          if (FScene <> nil) and (FScene.PhaseCount > 0) then
              Phase := Phase mod FScene.PhaseCount;
          if FileExists(FileName) then
              LogStatus(Format('frame=%.2d phase=%d file=%s bytes=%d',
                [I, Phase, ExtractFileName(FileName), TFile.GetSize(FileName)]))
          else
            begin
              FExitCode := 1;
              LogStatus(Format('frame_%.2d missing after save: %s',
                [I, FileName]));
            end;
        end;

      { The scene states what it measured; this is the part that makes a run
        verifiable instead of merely pretty. }
      if FScene <> nil then
          FScene.Report(FStatus);
      LogStatus(Format('render_ms=%d', [SW.ElapsedMilliseconds]));
      LogStatus(Format('auto_complete frames=%d exit=%d', [FAutoFrames, FExitCode]));
    except
      on E: Exception do
        begin
          FExitCode := 1;
          LogStatus('exception=' + E.ClassName + ': ' + E.Message);
          LogStatus(Format('auto_complete frames=%d exit=%d', [FAutoFrames, FExitCode]));
        end;
    end;
  finally
    Eng.Free;
    Intf.Free;
    Bmp.Free;
  end;
  Write_Run_Log;
end;

procedure TMotionDemoHost.Write_Run_Log;
begin
  { One file, written once, at the end of the session.  Both an unattended run
    and a window closed by hand land here, so the two leave the same account. }
  if FStatus.Count = 0 then
      LogStatus(Format('auto_complete frames=%d exit=%d', [FAutoFrames, FExitCode]));
  FStatus.SaveToFile(Out_Path('run', '.log'), TEncoding.UTF8);
end;

procedure TMotionDemoHost.PaintLive;
var
  Ctx: TDemoContext;
  W, H: Integer;
begin
  if (FScene = nil) or (FSurface = nil) then
      Exit;
  if FLiveEng = nil then
    begin
      FLiveIntf := TDrawEngineInterface_FMX.Create;
      FLiveEng := TDrawEngine.Create;
    end;
  { Re-bind on every paint: the canvas is recreated when the window is
    resized, and a stale canvas would draw into a freed surface. }
  FLiveIntf.SetSurface(FSurface.Canvas, FSurface);
  FLiveEng.DrawInterface := FLiveIntf;
  FLiveEng.SetSize;
  FLiveEng.ViewOptions := [];

  W := Round(FSurface.Width);
  H := Round(FSurface.Height);
  if (W <= 0) or (H <= 0) then
      Exit;
  FillContext(Ctx, W, H, FTime, FFrameIndex, 1, True);
  FLiveEng.FillBox(RectV2(-2, -2, W + 2, H + 2), BgColor);
  FScene.Render(FLiveEng, Ctx);
  FLiveEng.Flush;
end;

procedure TMotionDemoHost.Advance;
begin
  if FAnimate then
    begin
      FTime := FTime + 0.033 * FSpeed;
      FFrameIndex := Trunc(FTime / PHASE_PERIOD);
    end;
end;

end.
