unit _901_VclRenderEncode.Ui;

{
  THE INTERACTIVE FACE OF DEMO 901 (VCL)
  =====================================

  WHAT WAS WRONG BEFORE
  ---------------------
  The first version of this demo was a form with a blank client area: on show it
  ran the whole measurement on the UI thread and then called Halt.  A person who
  double clicked the exe saw an empty window for about a minute and could not
  tell a working program from a hung one.  Every number was real, and nobody
  could see or steer any of it.

  WHAT THIS UNIT IS
  -----------------
  A small operable lab window:

    * the measurement runs on a worker thread, so the window keeps painting,
      the clock keeps ticking and STOP works between lanes;
    * every run parameter a reader might want to change - quantiser, frame
      count, GOP, whether to sweep - is a control, not a recompile;
    * the results are three pages: the lane table with a large picture of the
      selected lane, the rate-distortion curves with a hover readout and
      click-to-select, and the raw log;
    * the numbers the report page quotes are recomputed here through
      _901_VclRenderEncode.Rd, so the two faces cannot disagree.

  THREADING CONTRACT
  ------------------
  The worker owns the lab and is the only thing that touches it.  Everything
  that writes the model below, or talks to the window, happens inside
  Synchronize, so the main thread never reads a half written lane.  A STOP
  request is a flag the worker reads in its own stage callback and the lab
  honours it between lanes: cancelling costs at most the encode already running.

  Every preview raster is cloned before the next quantiser replaces it, which is
  why the pictures stay on screen while the sweep reuses the same lab.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Types,
  System.UITypes,
  Winapi.Windows,
  Vcl.Graphics,
  Vcl.Imaging.pngimage,
  Vcl.Controls,
  Vcl.Dialogs,
  Z.Core,
  Z.Geometry2D,
  Z.MemoryRaster,
  Z.DrawEngine,
  Z.DrawEngine.VCL,
  _901_LabUi.Kit,
  _901_VclRenderEncode.Lanes,
  _901_VclRenderEncode.Rd;

type
  { Repaint request from the lab to its host.  A plain method type, so a VCL form
    can hand over one of its own methods and no anonymous types have to match
    across units. }
  TLabRefresh = procedure of object;

  TLabState = (lsIdle, lsRunning, lsDone, lsCancelled, lsFailed);
  TLabPage = (lpLanes, lpCurves, lpLog);

  TLabUi = class;

  { Runs one measurement off the UI thread and publishes into the UI. }
  TLabWorker = class(TThread)
  private
    FUi: TLabUi;
    FDir: string;
    FW, FH, FFps, FFrames, FQp, FGop: Integer;
    FQps: array of Integer;
    FSweep: Boolean;
    FLab: TRenderEncodeLab;
    FStage: string;
    FStageNo, FStageTotal: Integer;
    FCancelRequest: Boolean;
    FLanes: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FRows: array of TSweepRow;
    FRenderMs: Int64;
    FFrontEnd: Double;
    FStarted: Int64;
    function Elapsed_Ms: Int64;
    procedure Stage_Sink(const AText: string);
    procedure Do_Progress;
    procedure Do_Render_Done;
    procedure Do_Main_Pass;
    procedure Do_Last_Row;
    procedure Do_Done;
    procedure Do_Cancelled;
    procedure Do_Failed;
  protected
    procedure Execute; override;
  public
    constructor Create(AUi: TLabUi; const ADir: string; const AW, AH, AFps,
      AFrames, AQp, AGop: Integer; const AQps: array of Integer;
      const ASweep: Boolean);
    procedure Ask_Cancel;
  end;

  TLabUi = class
  private
    FT: TuiTheme;
    FW, FH, FFps: Integer;
    FOnRefresh: TLabRefresh;

    FQpS, FFramesS, FGopS: TuiSlider;
    FSweepB, FRunB, FStopB, FSaveB: TuiButton;
    FTabs: TuiTabs;

    FState: TLabState;
    FPage: TLabPage;
    FStage: string;
    FStageNo, FStageTotal: Integer;
    FElapsedMs: Int64;
    FDir: string;
    FStale: Boolean;
    FMessage: string;

    FLanes: array [0 .. LANE_COUNT - 1] of TLaneResult;
    FPrev: array [0 .. LANE_COUNT - 1] of TMRaster;
    FRows: array of TSweepRow;
    FHasRun: Boolean;
    FRenderMs: Int64;
    FRunFrames, FRunW, FRunH: Integer;
    FFrontEnd: Double;
    FBdr, FBdrLo, FBdrHi: array [0 .. 1] of Double;
    FBdrOk, FBdrSpan: array [0 .. 1] of Boolean;

    FSelLane: Integer;
    FHotRow: Integer;
    FHidden: array [0 .. LANE_COUNT - 1] of Boolean;
    FHotSeries: Integer;
    FMouseInChart: Boolean;
    FMouseX, FMouseY: Single;
    FZoom: Single;
    FPan: Single;
    FHotPoint: Integer;
    FChart: TDERect;
    FLog: TStringList;
    FLogTop: Integer;
    FSpinner: Integer;
    FWorker: TLabWorker;

    FBitmap: TBitmap;
    FIntf: TDrawEngineInterface_VCL;
    FEng: TDrawEngine;

    function Lane_Color(const AIndex: Integer): TDEColor;
    function Kbps_Text(const ABytes: Int64): string;
    function State_Text: string;
    function State_Color: TDEColor;
    function Lane_Row_Rect(const AIndex: Integer): TDERect;
    procedure Layout;
    procedure Refresh(ARepaint: Boolean = True);
    procedure Recover_Worker;
    procedure Recompute_Bdr;

    procedure Draw_Header;
    procedure Draw_Toolbar;
    procedure Draw_Tabs;
    procedure Draw_Status;
    procedure Draw_Lane_Page;
    procedure Draw_Curve_Page;
    procedure Draw_Log_Page;
    procedure Draw_Progress_Band;
    function Chart_Rect: TDERect;
    procedure Chart_Bounds(out AXMin, AXMax, AYMin, AYMax: Double);
    function Nearest_Point(const X, Y: Single; out ASeries, ARow: Integer): Boolean;
  public
    constructor Create(const AWidth, AHeight: Integer; const ADir: string;
      AOnRefresh: TLabRefresh);
    destructor Destroy; override;

    procedure Resize(const AWidth, AHeight: Integer);
    procedure Paint(ACanvas: TCanvas; const AWidth, AHeight: Integer);
    { The finished raster, once into FBitmap for saving and once onto a
      device context for the window. }
    procedure Copy_To_Bitmap;
    procedure Blit_To(const ADC: HDC);
    procedure Save_Png(const APath: string);

    function MouseMove(const X, Y: Integer): Boolean;
    function MouseDown(const X, Y: Integer): Boolean;
    function MouseUp(const X, Y: Integer): Boolean;
    function MouseWheel(const X, Y, ADelta: Integer): Boolean;
    function KeyDown(var AKey: Word): Boolean;

    procedure Start_Run;
    procedure Stop_Run;

    { Called from the worker thread through Synchronize only. }
    procedure Publish_Stage(const AText: string; const ANo, ATotal: Integer;
      const AElapsed: Int64);
    procedure Publish_Render_Done(const ARenderMs: Int64; const AFrontEnd: Double;
      const AElapsed: Int64);
    procedure Publish_Main_Pass(const ALanes: array of TLaneResult;
      const ALab: TRenderEncodeLab; const ARenderMs: Int64;
      const AFrontEnd: Double; const AElapsed: Int64);
    procedure Publish_Row(const ARow: TSweepRow; const AIndex, ATotal: Integer;
      const AElapsed: Int64);
    procedure Publish_Finish(const AState: TLabState; const AMsg: string;
      const AElapsed: Int64);

    property State: TLabState read FState;
    property Dir: string read FDir;
  end;

implementation

const
  LANE_TITLE: array [0 .. LANE_COUNT - 1] of string = (
    'x264 ippp', 'z264 ippp', 'x265 intra', 'z265 intra', 'x265 ippp');
  LANE_NOTE: array [0 .. LANE_COUNT - 1] of string = (
    'libx264  IPPP', 'z264  IPPP', 'libx265  all intra',
    'z265  IDR only', 'libx265  IPPP, no partner');

function Now_Ms: Int64;
begin
  Result := Trunc(Now * 86400000);
end;

{ ------------------------------- worker ----------------------------------- }

constructor TLabWorker.Create(AUi: TLabUi; const ADir: string; const AW, AH,
  AFps, AFrames, AQp, AGop: Integer; const AQps: array of Integer;
  const ASweep: Boolean);
var
  I, N: Integer;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FUi := AUi;
  FDir := ADir;
  FW := AW;
  FH := AH;
  FFps := AFps;
  FFrames := AFrames;
  FQp := AQp;
  FGop := AGop;
  FSweep := ASweep;
  N := 0;
  if ASweep then
    begin
      SetLength(FQps, Length(AQps) + 1);
      for I := Low(AQps) to High(AQps) do
        begin
          FQps[N] := AQps[I];
          Inc(N);
        end;
      FQps[N] := AQp;
      Inc(N);
      SetLength(FQps, N);
    end
  else
      SetLength(FQps, 0);
  { The lab names one stage per lane, so a sweep of N quantisers is N passes of
    LANE_COUNT stages.  Counting only the quantisers left the bar reading
    "step 23 / 13" before it was half done. }
  FStageTotal := LANE_COUNT * Max(1, Length(FQps));
end;

procedure TLabWorker.Ask_Cancel;
begin
  { The worker reads this in its own stage callback and cancels the lab from
    there, so no thread ever mutates the lab behind the worker's back. }
  FCancelRequest := True;
end;

function TLabWorker.Elapsed_Ms: Int64;
begin
  Result := Now_Ms - FStarted;
end;

procedure TLabWorker.Stage_Sink(const AText: string);
begin
  FStage := AText;
  Inc(FStageNo);
  if FCancelRequest then
      FLab.Request_Cancel;
  Synchronize(Do_Progress);
end;

procedure TLabWorker.Do_Progress;
begin
  if FUi <> nil then
      FUi.Publish_Stage(FStage, FStageNo, FStageTotal, Elapsed_Ms);
end;

procedure TLabWorker.Do_Render_Done;
begin
  if FUi <> nil then
      FUi.Publish_Render_Done(FRenderMs, FFrontEnd, Elapsed_Ms);
end;

procedure TLabWorker.Do_Main_Pass;
begin
  if FUi <> nil then
      FUi.Publish_Main_Pass(FLanes, FLab, FRenderMs, FFrontEnd, Elapsed_Ms);
end;

procedure TLabWorker.Do_Last_Row;
begin
  if (FUi <> nil) and (Length(FRows) > 0) then
      FUi.Publish_Row(FRows[High(FRows)], Length(FRows), Length(FQps), Elapsed_Ms);
end;

procedure TLabWorker.Do_Done;
begin
  if FUi <> nil then
      FUi.Publish_Finish(lsDone, '', Elapsed_Ms);
end;

procedure TLabWorker.Do_Cancelled;
begin
  if FUi <> nil then
      FUi.Publish_Finish(lsCancelled, 'stopped - partial results kept', Elapsed_Ms);
end;

procedure TLabWorker.Do_Failed;
begin
  if FUi <> nil then
      FUi.Publish_Finish(lsFailed, FStage, Elapsed_Ms);
end;

procedure TLabWorker.Execute;
var
  I, J, N, Qp, Tmp: Integer;
  Row: TSweepRow;
  Qs: array of Integer;
begin
  FStarted := Now_Ms;
  try
      FLab := TRenderEncodeLab.Create(FDir, FW, FH, FFps, FFrames, FQp, FGop);
      try
          { Stage notices arrive on this thread, which is where the cancel flag
            is read: the lab is only ever touched by the thread that owns it. }
          FLab.On_Stage := Stage_Sink;

          FStage := 'rasterising ' + IntToStr(FFrames) + ' frames';
          FFrontEnd := 0;
          Synchronize(Do_Progress);
          FLab.Render;
          FRenderMs := FLab.RenderMs;
          FFrontEnd := FLab.FrontEndPsnr;
          Synchronize(Do_Render_Done);

          FLab.Run_Lanes;
          if FLab.Cancelled then
            begin
              Synchronize(Do_Cancelled);
              Exit;
            end;

          for I := 0 to LANE_COUNT - 1 do
              FLanes[I] := FLab.Lane(I);
          Synchronize(Do_Main_Pass);

          if FSweep then
            begin
              N := Length(FQps);
              SetLength(Qs, N);
              for I := 0 to N - 1 do
                  Qs[I] := FQps[I];
              { Ascending QP is descending bitrate: the order a curve is read. }
              for I := 0 to N - 2 do
                  for J := 0 to N - 2 - I do
                      if Qs[J] > Qs[J + 1] then
                        begin
                          Tmp := Qs[J];
                          Qs[J] := Qs[J + 1];
                          Qs[J + 1] := Tmp;
                        end;

              SetLength(FRows, 0);
              for I := 0 to N - 1 do
                begin
                  Qp := Qs[I];
                  if Qp = FQp then
                    begin
                      Row.Qp := Qp;
                      for J := 0 to LANE_COUNT - 1 do
                          Row.Lanes[J] := FLanes[J];
                    end
                  else
                    begin
                      FLab.Set_Stream_Prefix('sweep_q' + IntToStr(Qp) + '_');
                      FLab.Set_Qp(Qp);
                      FStage := 'sweep QP ' + IntToStr(Qp);
                      Synchronize(Do_Progress);
                      FLab.Run_Lanes;
                      if FLab.Cancelled then
                        begin
                          FLab.Set_Stream_Prefix('');
                          Synchronize(Do_Cancelled);
                          Exit;
                        end;
                      Row.Qp := Qp;
                      for J := 0 to LANE_COUNT - 1 do
                          Row.Lanes[J] := FLab.Lane(J);
                    end;
                  SetLength(FRows, Length(FRows) + 1);
                  FRows[High(FRows)] := Row;
                  Synchronize(Do_Last_Row);
                end;
              FLab.Set_Stream_Prefix('');
              FLab.Set_Qp(FQp);
            end;
        finally
          FLab.On_Stage := nil;
          FLab.Free;
          FLab := nil;
        end;
      Synchronize(Do_Done);
    except
      on E: Exception do
        begin
          FStage := E.ClassName + ': ' + E.Message;
          Synchronize(Do_Failed);
        end;
    end;
end;

{ --------------------------------- ui ------------------------------------- }

constructor TLabUi.Create(const AWidth, AHeight: Integer; const ADir: string;
  AOnRefresh: TLabRefresh);
begin
  inherited Create;
  FT := TuiTheme.Dark;
  FFps := DEF_FPS;
  FW := Max(1100, AWidth);
  FH := Max(700, AHeight);
  FDir := ADir;
  FOnRefresh := AOnRefresh;
  FState := lsIdle;
  FPage := lpLanes;
  FSelLane := 0;
  FHotRow := -1;
  FHotSeries := -1;
  FHotPoint := -1;
  FZoom := 1;
  FPan := 0;
  FStage := 'idle';
  FStageTotal := LANE_COUNT;

  FLog := TStringList.Create;
  FLog.Add('RENDER  ->  ENCODE  ->  DECODE  ->  MEASURE');
  FLog.Add('');
  FLog.Add('RUN rasterises the animation once, encodes it with five encoders at');
  FLog.Add('the chosen quantiser, decodes every file back and scores it.  With');
  FLog.Add('SWEEP on, the same frames are re-encoded at six more quantisers so');
  FLog.Add('the curves on the CURVES page describe the same picture.');
  FLog.Add('');
  FLog.Add('STOP is honoured between lanes: it costs at most one encode.');
  FLog.Add('');
  FLog.Add('KEYS   space run    esc stop    1 2 3 pages   arrows lane / QP');
  FLog.Add('       s save png  w wheel zoom the curves');

  FBitmap := TBitmap.Create;
  FBitmap.PixelFormat := pf32bit;
  FBitmap.SetSize(FW, FH);
  FIntf := TDrawEngineInterface_VCL.Create;
  FEng := TDrawEngine.Create;

  FQpS := TuiSlider.Create(UiRect(0, 0, 200, 44), 'QUANTISER  QP', 14, 42, 1, True);
  FQpS.Value := DEF_QP;
  FFramesS := TuiSlider.Create(UiRect(0, 0, 200, 44), 'FRAMES', 8, 96, 4, True);
  FFramesS.Value := 40;
  FGopS := TuiSlider.Create(UiRect(0, 0, 160, 44), 'GOP', 1, 48, 1, True);
  FGopS.Value := DEF_GOP;

  FSweepB := TuiButton.Create(UiRect(0, 0, 10, 10), 'SWEEP', bkToggle);
  FSweepB.Toggled := True;
  FRunB := TuiButton.Create(UiRect(0, 0, 10, 10), 'RUN', bkPrimary);
  FStopB := TuiButton.Create(UiRect(0, 0, 10, 10), 'STOP', bkWarn);
  FStopB.Enabled := False;
  FSaveB := TuiButton.Create(UiRect(0, 0, 10, 10), 'SAVE PNG', bkGhost);

  FTabs := TuiTabs.Create(UiRect(0, 0, 10, 10), ['LANES', 'CURVES', 'LOG']);

  FRunB.OnClick := procedure
    begin
      Start_Run;
    end;
  FStopB.OnClick := procedure
    begin
      Stop_Run;
    end;
  FSaveB.OnClick := procedure
    var
      Dlg: TSaveDialog;
    begin
      Dlg := TSaveDialog.Create(nil);
      try
          Dlg.Filter := 'PNG image|*.png';
          Dlg.FileName := 'lab_view.png';
          if Dlg.Execute then
              Save_Png(Dlg.FileName);
      finally
          Dlg.Free;
      end;
    end;
  FTabs.OnChange := procedure
    begin
      FPage := TLabPage(FTabs.Index);
      Refresh;
    end;
  FQpS.OnChange := procedure
    begin
      { Results describe the old setting: say so instead of quietly showing
        numbers that no longer belong to the controls. }
      if FHasRun then
          FStale := True;
      Refresh;
    end;
  FFramesS.OnChange := procedure
    begin
      if FHasRun then
          FStale := True;
      Refresh;
    end;
  FGopS.OnChange := procedure
    begin
      if FHasRun then
          FStale := True;
      Refresh;
    end;

  Layout;
end;

destructor TLabUi.Destroy;
var
  I: Integer;
begin
  if FWorker <> nil then
    begin
      FWorker.Ask_Cancel;
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
  for I := 0 to LANE_COUNT - 1 do
      if FPrev[I] <> nil then
          FPrev[I].Free;
  FQpS.Free;
  FFramesS.Free;
  FGopS.Free;
  FSweepB.Free;
  FRunB.Free;
  FStopB.Free;
  FSaveB.Free;
  FTabs.Free;
  FLog.Free;
  FEng.Free;
  FIntf.Free;
  FBitmap.Free;
  inherited Destroy;
end;

{ A finished worker frees itself here, on the main thread and outside any
  Synchronize call: freeing it from inside its own callback would deadlock. }
procedure TLabUi.Recover_Worker;
begin
  if (FWorker <> nil) and (FState <> lsRunning) then
    begin
      FWorker.WaitFor;
      FWorker.Free;
      FWorker := nil;
    end;
end;

function TLabUi.Lane_Color(const AIndex: Integer): TDEColor;
begin
  case AIndex of
    0: Result := DEColor(0.24, 0.80, 0.90, 1);
    1: Result := DEColor(0.24, 0.88, 0.60, 1);
    2: Result := DEColor(1.00, 0.72, 0.26, 1);
    3: Result := DEColor(0.90, 0.42, 0.58, 1);
    4: Result := DEColor(0.66, 0.48, 0.96, 1);
  else
    Result := FT.InkDim;
  end;
end;

function TLabUi.Kbps_Text(const ABytes: Int64): string;
begin
  if ABytes <= 0 then
      Exit('n/a');
  Result := FormatFloat('0.0', ABytes / 1024) + ' KB';
end;

function TLabUi.State_Text: string;
begin
  case FState of
    lsIdle: Result := 'IDLE';
    lsRunning: Result := 'RUNNING';
    lsDone: Result := 'MEASURED';
    lsCancelled: Result := 'STOPPED';
    lsFailed: Result := 'FAILED';
  else
    Result := '?';
  end;
end;

function TLabUi.State_Color: TDEColor;
begin
  case FState of
    lsRunning: Result := FT.Warn;
    lsDone: Result := FT.Good;
    lsCancelled: Result := FT.InkDim;
    lsFailed: Result := FT.Bad;
  else
    Result := FT.InkFaint;
  end;
end;

procedure TLabUi.Refresh(ARepaint: Boolean);
begin
  if ARepaint and Assigned(FOnRefresh) then
      FOnRefresh();
end;

procedure TLabUi.Resize(const AWidth, AHeight: Integer);
begin
  if (FW = AWidth) and (FH = AHeight) then
      Exit;
  FW := Max(900, AWidth);
  FH := Max(600, AHeight);
  if (FBitmap.Width <> FW) or (FBitmap.Height <> FH) then
      FBitmap.SetSize(FW, FH);
  Layout;
end;

procedure TLabUi.Layout;
begin
  FQpS.Rect := UiRect(28, 74, 246, 118);
  FFramesS.Rect := UiRect(268, 74, 466, 118);
  FGopS.Rect := UiRect(488, 74, 636, 118);
  FSweepB.Rect := UiRect(654, 82, 742, 112);
  FRunB.Rect := UiRect(FW - 386, 82, FW - 282, 112);
  FStopB.Rect := UiRect(FW - 274, 82, FW - 170, 112);
  FSaveB.Rect := UiRect(FW - 162, 82, FW - 28, 112);
  FTabs.Rect := UiRect(28, 130, 380, 162);
end;

function TLabUi.Chart_Rect: TDERect;
begin
  Result := UiRect(74, 236, FW - 396, FH - 150);
end;

procedure TLabUi.Chart_Bounds(out AXMin, AXMax, AYMin, AYMax: Double);
var
  I, J: Integer;
  V, Lo, Hi: Double;
  Any: Boolean;
begin
  Lo := 1E9;
  Hi := -1E9;
  Any := False;
  for I := 0 to High(FRows) do
      for J := 0 to LANE_COUNT - 1 do
          if (not FHidden[J]) and FRows[I].Lanes[J].Ok and
            (FRows[I].Lanes[J].PsnrYuv > 0) then
            begin
              V := FRows[I].Lanes[J].PsnrYuv;
              Lo := Min(Lo, V);
              Hi := Max(Hi, V);
              Any := True;
            end;
  if not Any then
    begin
      AXMin := 1;
      AXMax := 10;
      AYMin := 30;
      AYMax := 50;
      Exit;
    end;
  AXMin := 1;
  AXMax := 10;
  { Symmetric padding around the measured quality band, then the wheel zoom. }
  if Hi - Lo < 2 then
      Hi := Lo + 2;
  AYMin := Lo - (Hi - Lo) * 0.10;
  AYMax := Hi + (Hi - Lo) * 0.10;
  V := (AYMax - AYMin) / 2;
  FPan := EnsureRange(FPan, -V, V);
  AYMin := AYMin + FPan + V * (1 - 1 / FZoom);
  AYMax := AYMax + FPan - V * (1 - 1 / FZoom);
  if AYMax - AYMin < 1 then
      AYMax := AYMin + 1;
end;

{ --- painting ------------------------------------------------------------ }

procedure TLabUi.Paint(ACanvas: TCanvas; const AWidth, AHeight: Integer);
begin
  Recover_Worker;
  Inc(FSpinner);
  Resize(AWidth, AHeight);

  FIntf.SetSize(RectV2(0, 0, FW, FH));
  FEng.DrawInterface := FIntf;
  FEng.SetSize;
  FEng.ViewOptions := [];

  FEng.FillBox(UiRect(0, 0, FW, FH), FT.Bg);
  Draw_Header;
  Draw_Toolbar;
  Draw_Tabs;

  case FPage of
    lpLanes: Draw_Lane_Page;
    lpCurves: Draw_Curve_Page;
    lpLog: Draw_Log_Page;
  end;

  if FState = lsRunning then
      Draw_Progress_Band;
  Draw_Status;
  FEng.Flush;

  Copy_To_Bitmap;
  Blit_To(ACanvas.Handle);
end;

{ The raster, row for row, into the bitmap that Save_Png writes out. }
procedure TLabUi.Copy_To_Bitmap;
var
  y, rows, row_bytes: Integer;
  src, dst: PByte;
begin
  rows := Min(FH, FIntf.Memory.Height);
  row_bytes := Min(FW, FIntf.Memory.Width) * 4;
  if (rows <= 0) or (row_bytes <= 0) then
      Exit;
  for y := 0 to rows - 1 do
    begin
      src := PByte(FIntf.Memory.ScanLine[y]);
      dst := PByte(FBitmap.ScanLine[y]);
      Move(src^, dst^, row_bytes);
    end;
end;

{ The raster straight onto the window, without a bitmap in between.
  Neither TBitmap.Draw nor BitBlt from the bitmap's own device context put a
  single pixel on this screen, while a plain FillRect did, and the very same
  bitmap saved to png held the page: the raster was never the problem, the
  bitmap's device context is.  SetDIBitsToDevice takes the raster's own bits and
  every parameter is spelled out here, so there is nothing left to guess at.
  A negative height means the first row of the raster is the top row of the
  picture. }
procedure TLabUi.Blit_To(const ADC: HDC);
var
  bmi: TBitmapInfo;
begin
  if (FIntf.Memory = nil) or (FIntf.Memory.Width <= 0) then
      Exit;
  FillChar(bmi, SizeOf(bmi), 0);
  bmi.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
  bmi.bmiHeader.biWidth := FIntf.Memory.Width;
  bmi.bmiHeader.biHeight := -FIntf.Memory.Height;
  bmi.bmiHeader.biPlanes := 1;
  bmi.bmiHeader.biBitCount := 32;
  bmi.bmiHeader.biCompression := BI_RGB;
  SetDIBitsToDevice(ADC, 0, 0, Min(FW, FIntf.Memory.Width),
    Min(FH, FIntf.Memory.Height), 0, 0, 0, FIntf.Memory.Height,
    FIntf.Memory.ScanLine[0], bmi, DIB_RGB_COLORS);
end;
procedure TLabUi.Save_Png(const APath: string);
var
  Png: TPngImage;
begin
  Png := TPngImage.Create;
  try
      Png.Assign(FBitmap);
      Png.SaveToFile(APath);
  finally
      Png.Free;
  end;
end;

{ The same Bjontegaard reading the report page quotes, recomputed from the rows
  this window is holding.  With seven quantisers the two halves of one sweep
  disagree by tens of points, so both halves are measured and a disagreement
  wider than fifteen points is reported as a span instead of a point. }
procedure TLabUi.Recompute_Bdr;
var
  N, Mid: Integer;

  procedure Do_Pair(const A, B, Slot: Integer);
  var
    CA, CB, HA, HB, LA, LB: TRdCurve;
    OkFull, OkHi, OkLo: Boolean;
    Full, Hi, Lo: Double;
  begin
    FBdrOk[Slot] := False;
    FBdrSpan[Slot] := False;
    CA := Collect_Curve(FRows, A, FRunFrames, FFps);
    CB := Collect_Curve(FRows, B, FRunFrames, FFps);
    Full := Bd_Rate_Percent(CA, CB, OkFull);
    if not OkFull then
        Exit;

    HA := Collect_Curve_Range(FRows, A, FRunFrames, FFps, Mid, N - 1);
    HB := Collect_Curve_Range(FRows, B, FRunFrames, FFps, Mid, N - 1);
    Hi := Bd_Rate_Percent(HA, HB, OkHi);
    LA := Collect_Curve_Range(FRows, A, FRunFrames, FFps, 0, Mid);
    LB := Collect_Curve_Range(FRows, B, FRunFrames, FFps, 0, Mid);
    Lo := Bd_Rate_Percent(LA, LB, OkLo);

    FBdrOk[Slot] := True;
    FBdr[Slot] := Full;
    if OkHi and OkLo and (Abs(Hi - Lo) > 15) then
      begin
        FBdrSpan[Slot] := True;
        FBdrLo[Slot] := Min(Hi, Lo);
        FBdrHi[Slot] := Max(Hi, Lo);
      end;
  end;

begin
  N := Length(FRows);
  FBdrOk[0] := False;
  FBdrOk[1] := False;
  if N < 5 then
      Exit;
  Mid := N div 2;
  Do_Pair(0, 1, 0);   { x264 versus h264 (Pascal), both IPPP }
  if FBdrOk[0] then
      Do_Pair(2, 3, 1); { x265 versus h265 (Pascal), both intra }
end;

procedure TLabUi.Draw_Header;
var
  R: TDERect;
  S: string;
begin
  UiText(FEng, 'Z.DrawEngine  /  TDrawEngineInterface_VCL  /  Z.FFMPEG.Writer  /  ' +
    'z264  /  z265', 10, UiRect(28, 16, FW - 400, 30), FT.InkFaint, uaLeft);
  UiText(FEng, 'Software render, five encoders, every file decoded back', 22,
    UiRect(28, 30, FW - 420, 64), FT.Ink, uaLeft);

  R := UiRect(FW - 372, 24, FW - 268, 56);
  FEng.FillBox(R, FT.Panel);
  FEng.DrawBox(R, State_Color, 1);
  UiText(FEng, State_Text, 12, R, State_Color, uaCenter);

  if FHasRun then
      S := Format('%.1f s', [FElapsedMs / 1000])
  else
      S := '';
  if S <> '' then
      UiText(FEng, S, 11, UiRect(FW - 258, 28, FW - 168, 52), FT.InkDim, uaLeft);
  if FStale then
      UiText(FEng, 'stale', 10, UiRect(FW - 172, 30, FW - 28, 50), FT.Warn, uaLeft);
end;

procedure TLabUi.Draw_Toolbar;
begin
  FEng.FillBox(UiRect(0, 66, FW, 122), FT.Panel);
  UiRule(FEng, 0, 122, FW, FT.Line);
  UiRule(FEng, 0, 66, FW, FT.Line);

  FQpS.Enabled := FState <> lsRunning;
  FFramesS.Enabled := FState <> lsRunning;
  FGopS.Enabled := FState <> lsRunning;
  FSweepB.Enabled := FState <> lsRunning;
  FRunB.Enabled := FState <> lsRunning;
  FStopB.Enabled := FState = lsRunning;

  FQpS.Draw(FEng, FT);
  FFramesS.Draw(FEng, FT);
  FGopS.Draw(FEng, FT);
  FSweepB.Draw(FEng, FT);
  FRunB.Draw(FEng, FT);
  FStopB.Draw(FEng, FT);
  FSaveB.Draw(FEng, FT);
end;

procedure TLabUi.Draw_Tabs;
begin
  FTabs.Draw(FEng, FT);
  if FState = lsRunning then
      { While the worker is running, the line says what it is doing instead of
        claiming nothing has been measured. }
      UiText(FEng, Format('%s   step %d of %d', [FStage, FStageNo, FStageTotal]),
        10, UiRect(396, 136, 760, 156), FT.Accent, uaLeft)
  else if Length(FRows) > 0 then
      UiText(FEng, Format('%d quantisers measured', [Length(FRows)]), 10,
        UiRect(396, 136, 700, 156), FT.InkFaint, uaLeft)
  else if FHasRun then
      UiText(FEng, 'no sweep: curves unavailable', 10,
        UiRect(396, 136, 700, 156), FT.InkFaint, uaLeft)
  else
      UiText(FEng, 'nothing measured yet - press RUN', 10,
        UiRect(396, 136, 700, 156), FT.Warn, uaLeft);
end;

procedure TLabUi.Draw_Status;
var
  S: string;
begin
  FEng.FillBox(UiRect(0, FH - 34, FW, FH), FT.Panel);
  UiRule(FEng, 0, FH - 34, FW, FT.Line);

  S := FDir;
  UiText(FEng, 'work dir  ' + S, 10, UiRect(28, FH - 28, FW * 0.55, FH - 8),
    FT.InkFaint, uaLeft);
  if FMessage <> '' then
      UiText(FEng, FMessage, 10, UiRect(FW * 0.55, FH - 28, FW - 28, FH - 8),
        FT.Warn, uaRight)
  else if FHasRun then
      UiText(FEng, Format('render %d ms   front end agreement %.2f dB   ' +
        'space reruns, 1/2/3 switch pages', [FRenderMs, FFrontEnd]), 10,
        UiRect(FW * 0.35, FH - 28, FW - 28, FH - 8), FT.InkFaint, uaRight)
  else
      UiText(FEng, 'space runs the measurement, 1/2/3 switch pages, s saves a png',
        10, UiRect(FW * 0.45, FH - 28, FW - 28, FH - 8), FT.InkFaint, uaRight);
end;

function TLabUi.Lane_Row_Rect(const AIndex: Integer): TDERect;
var
  Top: Single;
begin
  Top := 214 + AIndex * 62;
  Result := UiRect(28, Top, FW * 0.60, Top + 56);
end;

procedure TLabUi.Draw_Lane_Page;
var
  TITLES: array [0 .. 3] of string;
  NOTES: array [0 .. 3] of string;
  I, J: Integer;
  Px, Py: Single;
  Head: TDERect;
  R: TDERect;
  L, Peer: TLaneResult;
  Prev: TMRaster;
  Pv, Dst: TDERect;
  W, H, Dw, Dh, Dx, Dy: Single;
  Ink: TDEColor;
  Best, Worst: Double;
begin
  TITLES[0] := '1  RENDER';   NOTES[0] := 'VCL software raster';
  TITLES[1] := '2  ENCODE';   NOTES[1] := 'four encoders, same frames';
  TITLES[2] := '3  DECODE';   NOTES[2] := 'every stream decoded';
  TITLES[3] := '4  MEASURE';  NOTES[3] := 'bytes, PSNR, RD spans';
  if not FHasRun then
    begin
      { An idle window still has to say what it is going to do, so the empty
        state is the pipeline: four stages, the five lanes that will feed them,
        and the keys that drive it. }
      R := UiRect(28, 200, FW - 28, FH - 60);
      FEng.FillBox(R, FT.Panel);
      FEng.DrawBox(R, FT.Line, 1);
      UiText(FEng, 'Ready. One rendered clip, five encoders, every file decoded back.',
        18, UiRect(48, 218, FW - 48, 250), FT.Ink, uaLeft);
      if FState = lsRunning then
          UiText(FEng, Format('%s  -  step %d of %d. The window stays live while ' +
            'it works and ESC lands between lanes.',
            [FStage, FStageNo, FStageTotal]), 12,
            UiRect(48, 252, FW - 380, 292), FT.Accent, uaLeft)
      else
          UiText(FEng, 'Nothing is measured until you press RUN. The window stays live ' +
            'while it works and STOP lands between lanes.', 12,
            UiRect(48, 252, FW - 380, 292), FT.InkDim, uaLeft);

      for I := 0 to 3 do
        begin
          Pv := UiRect(48 + I * 244, 316, 48 + I * 244 + 224, 396);
          FEng.FillBox(Pv, FT.PanelAlt);
          FEng.DrawBox(Pv, FT.Line, 1);
          UiText(FEng, TITLES[I], 12, UiInset(Pv, 12, 8), FT.Ink, uaLeft);
          UiText(FEng, NOTES[I], 9, UiRect(UiL(Pv) + 12, UiT(Pv) + 30, UiR(Pv) - 12,
            UiB(Pv) - 8), FT.InkFaint, uaLeft);
          if I < 3 then
            begin
              FEng.DrawLine(Vec2(UiR(Pv) + 6, 356), Vec2(UiR(Pv) + 16, 356), FT.Line, 2);
              FEng.DrawLine(Vec2(UiR(Pv) + 10, 352), Vec2(UiR(Pv) + 16, 356), FT.Line, 2);
              FEng.DrawLine(Vec2(UiR(Pv) + 10, 360), Vec2(UiR(Pv) + 16, 356), FT.Line, 2);
            end;
        end;

      for I := 0 to LANE_COUNT - 1 do
        begin
          Px := 48 + (I mod 2) * 460;
          Py := 424 + (I div 2) * 34;
          FEng.FillEllipse(UiRect(Px, Py + 8, Px + 10, Py + 18), Lane_Color(I));
          UiText(FEng, LANE_TITLE[I], 12, UiRect(Px + 20, Py, Px + 200, Py + 26),
            FT.InkDim, uaLeft);
          UiText(FEng, LANE_NOTE[I], 9, UiRect(Px + 210, Py + 3, Px + 430, Py + 24),
            FT.InkFaint, uaLeft);
        end;

      UiRule(FEng, 48, 520, FW - 400, FT.Line);
      UiText(FEng, 'SPACE  run    1 / 2 / 3  lanes, curves, log    S  save png    ' +
        'ESC  stop    wheel  zoom curves', 10, UiRect(48, 532, FW - 400, 552),
        FT.InkFaint, uaLeft);
      Exit;
    end;

  { Row header. }
  Head := UiRect(28, 186, FW * 0.60, 210);
  UiText(FEng, 'LANE', 9, UiRect(Head[0, 0], Head[0, 1], Head[0, 0] + 150, Head[1, 1]),
    FT.InkFaint, uaLeft);
  UiText(FEng, 'BYTES', 9, UiRect(Head[0, 0] + 160, Head[0, 1], Head[0, 0] + 250,
    Head[1, 1]), FT.InkFaint, uaLeft);
  UiText(FEng, 'PSNR YUV', 9, UiRect(Head[0, 0] + 260, Head[0, 1], Head[0, 0] + 360,
    Head[1, 1]), FT.InkFaint, uaLeft);
  UiText(FEng, 'ENCODE', 9, UiRect(Head[0, 0] + 370, Head[0, 1], Head[0, 0] + 440,
    Head[1, 1]), FT.InkFaint, uaLeft);
  UiText(FEng, 'DECODE', 9, UiRect(Head[0, 0] + 450, Head[0, 1], Head[0, 0] + 520,
    Head[1, 1]), FT.InkFaint, uaLeft);
  UiText(FEng, 'VS PARTNER', 9, UiRect(Head[0, 0] + 540, Head[0, 1], Head[1, 0],
    Head[1, 1]), FT.InkFaint, uaLeft);

  for I := 0 to LANE_COUNT - 1 do
    begin
      R := Lane_Row_Rect(I);
      L := FLanes[I];
      if I = FSelLane then
        begin
          FEng.FillBox(R, FT.PanelAlt);
          FEng.FillBox(UiRect(UiL(R), UiT(R), UiL(R) + 4, UiB(R)), Lane_Color(I));
        end
      else if I = FHotRow then
          FEng.FillBox(R, FT.Panel);
      FEng.FillBox(UiRect(UiL(R), UiB(R) - 1, UiR(R), UiB(R)), FT.Line);

      FEng.FillEllipse(UiRect(UiL(R) + 14, UiT(R) + 18, UiL(R) + 26, UiT(R) + 30),
        Lane_Color(I));
      if I = FSelLane then
          Ink := FT.Ink
      else
          Ink := FT.InkDim;
      UiText(FEng, LANE_TITLE[I], 13, UiRect(UiL(R) + 34, UiT(R) + 8, UiL(R) + 150,
        UiT(R) + 26), Ink, uaLeft);
      UiText(FEng, LANE_NOTE[I], 9, UiRect(UiL(R) + 34, UiT(R) + 28, UiL(R) + 156,
        UiT(R) + 42), FT.InkFaint, uaLeft);

      if L.Ok then
        begin
          UiText(FEng, Kbps_Text(L.Bytes), 13, UiRect(UiL(R) + 160, UiT(R) + 8,
            UiL(R) + 250, UiT(R) + 26), FT.Ink, uaLeft);
          UiText(FEng, FormatFloat('0.00', L.PsnrYuv) + ' dB', 13,
            UiRect(UiL(R) + 260, UiT(R) + 8, UiL(R) + 360, UiT(R) + 26),
            Lane_Color(I), uaLeft);
          UiText(FEng, IntToStr(L.EncodeMs) + ' ms', 12, UiRect(UiL(R) + 370,
            UiT(R) + 8, UiL(R) + 440, UiT(R) + 26), FT.InkDim, uaLeft);
          UiText(FEng, IntToStr(L.DecodeMs) + ' ms', 12, UiRect(UiL(R) + 450,
            UiT(R) + 8, UiL(R) + 520, UiT(R) + 26), FT.InkDim, uaLeft);
          if L.Pair >= 0 then
            begin
              Peer := FLanes[L.Pair];
              UiText(FEng, Format('%s dB   %s%% bytes', [UiSigned(L.PsnrYuv - Peer.PsnrYuv, '0.00'),
                UiSigned((L.Bytes / Max(1, Peer.Bytes) - 1) * 100, '0')]), 11,
                UiRect(UiL(R) + 540, UiT(R) + 8, UiR(R) - 8, UiT(R) + 26),
                FT.InkDim, uaLeft);
            end
          else
              UiText(FEng, Format('at %s%% of the intra bytes, %s dB',
                [FormatFloat('0', L.Bytes / Max(1, FLanes[LANE_X265_INTRA].Bytes) * 100),
                 UiSigned(L.PsnrYuv - FLanes[LANE_X265_INTRA].PsnrYuv, '0.00')]), 11,
                UiRect(UiL(R) + 540, UiT(R) + 8, UiR(R) - 8, UiT(R) + 26),
                DEColor(0.72, 0.62, 0.42, 1), uaLeft);
        end
      else
          UiText(FEng, 'failed: ' + L.Detail, 11, UiRect(UiL(R) + 160, UiT(R) + 8,
            UiR(R) - 8, UiT(R) + 26), FT.Bad, uaLeft);
    end;

  { Selected lane, large: the picture the decoder produced, with its own numbers
    spelled out.  This is the "look at the pixels" half of the page. }
  R := UiRect(FW * 0.60 + 20, 186, FW - 28, FH - 60);
  FEng.FillBox(R, FT.Panel);
  FEng.DrawBox(R, FT.Line, 1);

  L := FLanes[FSelLane];
  UiText(FEng, LANE_TITLE[FSelLane], 16, UiRect(UiL(R) + 16, UiT(R) + 12,
    UiR(R) - 16, UiT(R) + 36), Lane_Color(FSelLane), uaLeft);
  UiText(FEng, LANE_NOTE[FSelLane] + '   /   QP ' + IntToStr(Round(FQpS.Value)), 10,
    UiRect(UiL(R) + 16, UiT(R) + 36, UiR(R) - 16, UiT(R) + 52), FT.InkFaint, uaLeft);

  Pv := UiRect(UiL(R) + 16, UiT(R) + 60, UiR(R) - 16, UiT(R) + 60 +
    (UiW(R) - 32) * 9 / 16);
  FEng.FillBox(Pv, FT.Bg);
  Prev := FPrev[FSelLane];
  if (Prev <> nil) and (Prev.Width > 0) then
    begin
      W := Prev.Width;
      H := Prev.Height;
      if W / H > UiW(Pv) / UiH(Pv) then
        begin
          Dw := UiW(Pv);
          Dh := Dw * H / W;
        end
      else
        begin
          Dh := UiH(Pv);
          Dw := Dh * W / H;
        end;
      Dx := UiL(Pv) + (UiW(Pv) - Dw) / 2;
      Dy := UiT(Pv) + (UiH(Pv) - Dh) / 2;
      FEng.DrawPicture(Prev, RectV2(0, 0, W, H), RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
    end;
  FEng.DrawBox(Pv, FT.Line, 1);

  if L.Ok then
    begin
      UiText(FEng, Format('frame 40 of %d   %dx%d   %d fps', [L.Frames, FRunW, FRunH, FFps]),
        10, UiRect(UiL(Pv), UiB(Pv) + 6, UiR(Pv), UiB(Pv) + 20), FT.InkFaint, uaLeft);
      UiText(FEng, Format('%s bytes   %s   bpp', [IntToStr(L.Bytes),
        FormatFloat('0.0000', L.Bytes * 8 / (Max(1, FRunW) * Max(1, FRunH) * Max(1, L.Frames)))]), 12,
        UiRect(UiL(R) + 16, UiB(Pv) + 30, UiR(R) - 16, UiB(Pv) + 50), FT.Ink, uaLeft);
      UiText(FEng, Format('PSNR  Y %.2f   U %.2f   V %.2f   YUV %.2f dB', [L.PsnrY,
        L.PsnrU, L.PsnrV, L.PsnrYuv]), 12,
        UiRect(UiL(R) + 16, UiB(Pv) + 52, UiR(R) - 16, UiB(Pv) + 72),
        Lane_Color(FSelLane), uaLeft);
      UiText(FEng, Format('encode %d ms   decode %d ms   %d frames decoded', [L.EncodeMs,
        L.DecodeMs, L.Decoded]), 11,
        UiRect(UiL(R) + 16, UiB(Pv) + 74, UiR(R) - 16, UiB(Pv) + 92), FT.InkDim, uaLeft);
      if L.Detail <> '' then
          UiText(FEng, L.Detail, 10, UiRect(UiL(R) + 16, UiB(Pv) + 94, UiR(R) - 16,
            UiB(Pv) + 110), FT.Warn, uaLeft);
    end
  else
    begin
      UiText(FEng, 'This lane failed. The message is the whole story:', 12,
        UiRect(UiL(R) + 16, UiB(Pv) + 30, UiR(R) - 16, UiB(Pv) + 50), FT.Bad, uaLeft);
      UiText(FEng, L.Detail, 11, UiRect(UiL(R) + 16, UiB(Pv) + 52, UiR(R) - 16,
        UiB(Pv) + 120), FT.InkDim, uaLeft);
    end;

  { The pair reading, in one line each, under the big picture - the same claim
    the report page makes, so the window and the page agree. }
  Best := UiB(R) - 62;
  UiRule(FEng, UiL(R) + 16, Best, UiR(R) - 16, FT.Line);
  if FBdrOk[0] then
    begin
      if FBdrSpan[0] then
          UiText(FEng, Format('equal quality, H.264:  z264 needs %s..%s%% more ' +
            'bitrate than x264', [UiSigned(FBdrLo[0], '0'), UiSigned(FBdrHi[0], '0')]),
            11, UiRect(UiL(R) + 16, Best + 8, UiR(R) - 16, Best + 26), FT.Warn, uaLeft)
      else
          UiText(FEng, Format('equal quality, H.264:  z264 needs %s%% more bitrate',
            [UiSigned(FBdr[0], '0')]), 11,
            UiRect(UiL(R) + 16, Best + 8, UiR(R) - 16, Best + 26), FT.Warn, uaLeft);
    end;
  if FBdrOk[1] then
    begin
      if FBdrSpan[1] then
          UiText(FEng, Format('equal quality, H.265:  z265 intra needs %s..%s%% more ' +
            'bitrate than x265 intra', [UiSigned(FBdrLo[1], '0'), UiSigned(FBdrHi[1], '0')]),
            11, UiRect(UiL(R) + 16, Best + 28, UiR(R) - 16, Best + 46), FT.Warn, uaLeft)
      else
          UiText(FEng, Format('equal quality, H.265:  z265 intra needs %s%% more bitrate',
            [UiSigned(FBdr[1], '0')]), 11,
            UiRect(UiL(R) + 16, Best + 28, UiR(R) - 16, Best + 46), FT.Warn, uaLeft);
    end
  else if Length(FRows) = 0 then
      UiText(FEng, 'no sweep, so no equal-quality number: turn SWEEP on and rerun', 10,
        UiRect(UiL(R) + 16, Best + 8, UiR(R) - 16, Best + 26), FT.InkFaint, uaLeft);
end;

procedure TLabUi.Draw_Curve_Page;
var
  I, J, K: Integer;
  Ch: TDERect;
  YMin, YMax, XMin, XMax: Double;
  Pm, Pt, Pb, Y0, X0, X1, Y1: Single;
  V, Py, Px: Single;
  Lr, Lgr: TDERect;
  Ticks: array [0 .. 9] of Integer;
  TickCount, TickStep: Integer;
  Val_: Double;
  Ink: TDEColor;
  Pts: TArrayVec2;
  Rate_: Double;
  Rx: Single;
  Best, BestRate, BestPsnr: Double;

  function X_Of(const Kbps: Double): Single;
  begin
    Result := X0 + (Log10(Max(1, Kbps)) - Log10(64)) / (Log10(8192) - Log10(64)) * (X1 - X0);
  end;

  function Y_Of(const Db: Double): Single;
  begin
    if YMax <= YMin then
        Exit(Y1);
    Result := Y1 - (Db - YMin) / (YMax - YMin) * (Y1 - Y0);
  end;

begin
  if Length(FRows) = 0 then
    begin
      UiText(FEng, 'No curves: this run has no sweep', 18,
        UiRect(28, 200, FW - 28, 230), FT.Ink, uaLeft);
      UiText(FEng, 'Turn SWEEP on in the toolbar and press RUN. The sweep re-encodes ' +
        'the same rendered frames at six more quantisers; nothing is re-rendered, so ' +
        'the curves differ only by the quantiser.', 12,
        UiRect(28, 236, FW - 420, 290), FT.InkDim, uaLeft);
      Exit;
    end;

  Ch := Chart_Rect;
  Chart_Bounds(XMin, XMax, YMin, YMax);

  FEng.FillBox(Ch, FT.Panel);
  FEng.DrawBox(Ch, FT.Line, 1);

  X0 := UiL(Ch) + 56;
  X1 := UiR(Ch) - 16;
  Y0 := UiT(Ch) + 16;
  Y1 := UiB(Ch) - 34;

  { Horizontal grid every 2 dB, labelled. }
  TickStep := 2;
  Val_ := Ceil(YMin / TickStep) * TickStep;
  while Val_ <= YMax do
    begin
      Py := Y_Of(Val_);
      FEng.DrawLine(Vec2(X0, Py), Vec2(X1, Py), DEColor(0.10, 0.12, 0.16, 1), 1);
      UiText(FEng, FormatFloat('0', Val_) + ' dB', 9,
        UiRect(UiL(Ch) + 4, Py - 8, X0 - 6, Py + 8), FT.InkFaint, uaRight);
      Val_ := Val_ + TickStep;
    end;

  { Vertical grid at 2x bitrate steps, labelled where they fit. }
  TickCount := 0;
  Val_ := 64;
  while (Val_ <= 8192) and (TickCount <= High(Ticks)) do
    begin
      Ticks[TickCount] := Round(Val_);
      Inc(TickCount);
      Val_ := Val_ * 2;
    end;
  TickStep := 1;
  if TickCount > 8 then
      TickStep := 2;
  for I := 0 to TickCount - 1 do
    begin
      Px := X_Of(Ticks[I]);
      FEng.DrawLine(Vec2(Px, Y0), Vec2(Px, Y1), DEColor(0.10, 0.12, 0.16, 1), 1);
      if (I mod TickStep) = 0 then
          UiText(FEng, IntToStr(Ticks[I]), 9, UiRect(Px - 30, Y1 + 6, Px + 30, Y1 + 20),
            FT.InkFaint, uaCenter);
    end;
  UiText(FEng, 'kbit/s, logarithmic', 9, UiRect(X0, Y1 + 20, X1, Y1 + 34),
    FT.InkFaint, uaLeft);
  UiText(FEng, 'PSNR YUV, dB', 9, UiRect(UiL(Ch) + 4, UiT(Ch) + 2, UiL(Ch) + 120,
    UiT(Ch) + 14), FT.InkFaint, uaLeft);

  { One polyline per visible lane, points on the measured quantisers. }
  for I := 0 to LANE_COUNT - 1 do
    begin
      if FHidden[I] then
          Continue;
      SetLength(Pts, 0);
      for J := 0 to High(FRows) do
          if FRows[J].Lanes[I].Ok and (FRows[J].Lanes[I].PsnrYuv > 0) then
            begin
              SetLength(Pts, Length(Pts) + 1);
              Pts[High(Pts)] := Vec2(X_Of(Lane_Kbps(FRows[J].Lanes[I], FRunFrames, FFps)),
                Y_Of(FRows[J].Lanes[I].PsnrYuv));
            end;
      if Length(Pts) >= 4 then
          FEng.DrawArrayLine(Pts, False, Lane_Color(I), 2);
      for K := 0 to High(Pts) do
          FEng.FillEllipse(UiRect(Pts[K][0] - 3, Pts[K][1] - 3, Pts[K][0] + 3,
            Pts[K][1] + 3), Lane_Color(I));
    end;

  FChart := Ch;
  { Hover readout: the nearest measured point, ringed, plus its numbers. }
  if FHotPoint >= 0 then
    begin
      I := FHotSeries;
      J := FHotPoint;
      if (I >= 0) and (J <= High(FRows)) and FRows[J].Lanes[I].Ok then
        begin
          Px := X_Of(Lane_Kbps(FRows[J].Lanes[I], FRunFrames, FFps));
          Py := Y_Of(FRows[J].Lanes[I].PsnrYuv);
          FEng.DrawEllipse(UiRect(Px - 7, Py - 7, Px + 7, Py + 7), FT.Ink);
          FEng.DrawLine(Vec2(Px, Y0), Vec2(Px, Y1), DEColor(0.35, 0.40, 0.50, 1), 1);
          Lgr := UiRect(Px + 10, Py - 46, Px + 232, Py - 6);
          if UiL(Lgr) + 222 > X1 then
              Lgr := UiOffset(Lgr, -(240), 0);
          FEng.FillBox(Lgr, FT.PanelHot);
          FEng.DrawBox(Lgr, Lane_Color(I), 1);
          UiText(FEng, LANE_TITLE[I] + '   QP ' + IntToStr(FRows[J].Qp), 10,
            UiInset(Lgr, 8, 3), FT.Ink, uaLeft);
          UiText(FEng, Format('%s   %.2f dB', [Kbps_Text(FRows[J].Lanes[I].Bytes),
            FRows[J].Lanes[I].PsnrYuv]), 10,
            UiRect(UiL(Lgr) + 8, UiT(Lgr) + 17, UiR(Lgr) - 8, UiB(Lgr) - 4),
            Lane_Color(I), uaLeft);
        end;
    end;

  { The cursor readout: while the pointer is inside the plot, a guide follows it
    and every visible lane reports the measurement sitting closest to that
    bitrate.  This is what makes the curves answer a question - "and at 800
    kbit/s?" - instead of just showing five polylines. }
  if FMouseInChart and (not (FHotPoint >= 0)) and (X1 > X0) then
    begin
      Rx := EnsureRange(FMouseX, X0, X1);
      Rate_ := Power(10, Log10(64) + (Rx - X0) / (X1 - X0) *
        (Log10(8192) - Log10(64)));
      FEng.DrawLine(Vec2(Rx, Y0), Vec2(Rx, Y1), DEColor(0.30, 0.34, 0.42, 1), 1);
      Lgr := UiRect(X0 + 10, Y0 + 10, X0 + 268, Y0 + 34 + LANE_COUNT * 18);
      FEng.FillBox(Lgr, FT.PanelHot);
      FEng.DrawBox(Lgr, FT.Line, 1);
      UiText(FEng, FormatFloat('0', Rate_) + ' kbit/s', 11,
        UiInset(Lgr, 10, 5), FT.Ink, uaLeft);
      for I := 0 to LANE_COUNT - 1 do
        begin
          if FHidden[I] then
              Continue;
          Best := 1E18;
          BestRate := 0;
          BestPsnr := 0;
          for J := 0 to High(FRows) do
            if FRows[J].Lanes[I].Ok then
              begin
                Val_ := Lane_Kbps(FRows[J].Lanes[I], FRunFrames, FFps);
                V := Abs(Rx - X_Of(Val_));
                if V < Best then
                  begin
                    Best := V;
                    BestRate := Val_;
                    BestPsnr := FRows[J].Lanes[I].PsnrYuv;
                  end;
              end;
          if Best < 1E17 then
            begin
              Py := Y_Of(BestPsnr);
              FEng.DrawEllipse(UiRect(X_Of(BestRate) - 5, Py - 5, X_Of(BestRate) + 5,
                Py + 5), Lane_Color(I));
              FEng.FillEllipse(UiRect(UiL(Lgr) + 12, UiT(Lgr) + 22 + I * 18,
                UiL(Lgr) + 20, UiT(Lgr) + 30 + I * 18), Lane_Color(I));
              UiText(FEng, Format('%s  %.2f dB  %.0f kbit/s',
                [LANE_TITLE[I], BestPsnr, BestRate]), 9,
                UiRect(UiL(Lgr) + 26, UiT(Lgr) + 18 + I * 18, UiR(Lgr) - 8,
                UiT(Lgr) + 34 + I * 18), FT.InkDim, uaLeft);
            end;
        end;
    end;
  { Side panel: legend with toggles, the equal-quality span, and how to read it. }
  Lr := UiRect(FW - 372, 186, FW - 28, FH - 60);
  FEng.FillBox(Lr, FT.Panel);
  FEng.DrawBox(Lr, FT.Line, 1);
  UiText(FEng, 'SERIES  (click to hide)', 9, UiRect(UiL(Lr) + 14, UiT(Lr) + 10,
    UiR(Lr) - 14, UiT(Lr) + 24), FT.InkFaint, uaLeft);
  for I := 0 to LANE_COUNT - 1 do
    begin
      Py := UiT(Lr) + 32 + I * 26;
      Ink := Lane_Color(I);
      if FHidden[I] then
          Ink := DEColor(0.25, 0.28, 0.33, 1);
      FEng.FillEllipse(UiRect(UiL(Lr) + 16, Py + 4, UiL(Lr) + 26, Py + 14), Ink);
      UiText(FEng, LANE_TITLE[I], 11, UiRect(UiL(Lr) + 34, Py, UiR(Lr) - 14, Py + 18),
        Ink, uaLeft);
      if I = FHotSeries then
          FEng.DrawBox(UiRect(UiL(Lr) + 10, Py - 2, UiR(Lr) - 10, Py + 20), FT.Line, 1);
    end;

  Py := UiT(Lr) + 32 + LANE_COUNT * 26 + 10;
  UiRule(FEng, UiL(Lr) + 14, Py, UiR(Lr) - 14, FT.Line);
  if FBdrOk[0] then
    begin
      if FBdrSpan[0] then
          UiText(FEng, Format('equal quality  H.264  z264 %s..%s%%',
            [UiSigned(FBdrLo[0], '0'), UiSigned(FBdrHi[0], '0')]), 11,
            UiRect(UiL(Lr) + 14, Py + 8, UiR(Lr) - 14, Py + 26), FT.Warn, uaLeft)
      else
          UiText(FEng, Format('equal quality  H.264  z264 %s%%', [UiSigned(FBdr[0], '0')]),
            11, UiRect(UiL(Lr) + 14, Py + 8, UiR(Lr) - 14, Py + 26), FT.Warn, uaLeft);
    end;
  if FBdrOk[1] then
    begin
      if FBdrSpan[1] then
          UiText(FEng, Format('equal quality  H.265  z265 %s..%s%%',
            [UiSigned(FBdrLo[1], '0'), UiSigned(FBdrHi[1], '0')]), 11,
            UiRect(UiL(Lr) + 14, Py + 26, UiR(Lr) - 14, Py + 44), FT.Warn, uaLeft)
      else
          UiText(FEng, Format('equal quality  H.265  z265 %s%%', [UiSigned(FBdr[1], '0')]),
            11, UiRect(UiL(Lr) + 14, Py + 26, UiR(Lr) - 14, Py + 44), FT.Warn, uaLeft);
    end;
  UiText(FEng, 'A range means the two halves of the sweep disagree:', 9,
    UiRect(UiL(Lr) + 14, Py + 50, UiR(Lr) - 14, Py + 64), FT.InkFaint, uaLeft);
  UiText(FEng, 'the cost changes with the operating point, so a single', 9,
    UiRect(UiL(Lr) + 14, Py + 64, UiR(Lr) - 14, Py + 78), FT.InkFaint, uaLeft);
  UiText(FEng, 'number would be a property of the interval.', 9,
    UiRect(UiL(Lr) + 14, Py + 78, UiR(Lr) - 14, Py + 92), FT.InkFaint, uaLeft);

  UiText(FEng, 'click a point to select that lane and quantiser, wheel to zoom',
    9, UiRect(UiL(Lr) + 14, UiB(Lr) - 22, UiR(Lr) - 14, UiB(Lr) - 8), FT.InkFaint,
    uaLeft);
end;

procedure TLabUi.Draw_Log_Page;
var
  R: TDERect;
  I, Fit, Top: Integer;
begin
  R := UiRect(28, 186, FW - 28, FH - 60);
  FEng.FillBox(R, FT.Panel);
  FEng.DrawBox(R, FT.Line, 1);
  Fit := Trunc((UiH(R) - 24) / 16);
  Top := EnsureRange(FLogTop, 0, Max(0, FLog.Count - Fit));
  FLogTop := Top;
  for I := 0 to Fit - 1 do
    begin
      if Top + I > FLog.Count - 1 then
          Break;
      UiText(FEng, FLog[Top + I], 11,
        UiRect(UiL(R) + 14, UiT(R) + 12 + I * 16, UiR(R) - 14, UiT(R) + 26 + I * 16),
        FT.InkDim, uaLeft);
    end;
  UiText(FEng, Format('%d lines   wheel scrolls   home/end jump', [FLog.Count]), 9,
    UiRect(UiL(R) + 14, UiB(R) - 18, UiR(R) - 14, UiB(R) - 4), FT.InkFaint, uaLeft);
end;

procedure TLabUi.Draw_Progress_Band;
var
  R: TDERect;
  Frac: Single;
  I, K: Integer;
  Cx, Cy, Rad: Single;
  A: Double;
  P: array [0 .. 1] of TVec2;
begin
  R := UiRect(28, FH - 96, FW - 28, FH - 44);
  FEng.FillBox(R, FT.PanelAlt);
  FEng.DrawBox(R, FT.Warn, 1);

  { Spinner: eight dots on a circle, one bright, so a viewer can see the program
    breathing even while libx265 is busy with one frame. }
  Cx := UiL(R) + 24;
  Cy := (UiT(R) + UiB(R)) / 2;
  Rad := 9;
  for I := 0 to 7 do
    begin
      A := (I / 8) * 2 * Pi;
      if ((FSpinner + I) mod 8) = 0 then
        begin
          P[1] := Vec2(Cx + Cos(A) * Rad, Cy + Sin(A) * Rad);
          FEng.FillEllipse(RectV2(P[1][0] - 3, P[1][1] - 3, P[1][0] + 3, P[1][1] + 3),
            FT.Warn);
        end
      else
        begin
          P[1] := Vec2(Cx + Cos(A) * Rad, Cy + Sin(A) * Rad);
          FEng.FillEllipse(RectV2(P[1][0] - 2, P[1][1] - 2, P[1][0] + 2, P[1][1] + 2),
            FT.Line);
        end;
    end;

  UiText(FEng, FStage, 13, UiRect(UiL(R) + 48, UiT(R) + 6, UiR(R) - 220, UiT(R) + 26),
    FT.Ink, uaLeft);
  UiText(FEng, Format('step %d / %d      %.1f s', [FStageNo, FStageTotal,
    FElapsedMs / 1000]), 10, UiRect(UiR(R) - 210, UiT(R) + 8, UiR(R) - 14, UiT(R) + 24),
    FT.InkDim, uaRight);

  if FStageTotal > 0 then
      Frac := EnsureRange(FStageNo / FStageTotal, 0, 1)
  else
      Frac := 0;
  FEng.FillBox(UiRect(UiL(R) + 48, UiB(R) - 16, UiR(R) - 14, UiB(R) - 10), FT.Line);
  if Frac > 0 then
      FEng.FillBox(UiRect(UiL(R) + 48, UiB(R) - 16, UiL(R) + 48 +
        (UiW(R) - 62) * Frac, UiB(R) - 10), FT.Warn);
end;

{ --- input --------------------------------------------------------------- }

function TLabUi.Nearest_Point(const X, Y: Single; out ASeries, ARow: Integer): Boolean;
var
  I, J: Integer;
  Ch: TDERect;
  YMin, YMax, XMin, XMax: Double;
  Px, Py, D, Best: Single;
begin
  Result := False;
  ASeries := -1;
  ARow := -1;
  Best := 18;

  Ch := Chart_Rect;
  if not UiHit(Ch, X, Y) then
      Exit;

  Chart_Bounds(XMin, XMax, YMin, YMax);
  for I := 0 to LANE_COUNT - 1 do
    begin
      if FHidden[I] then
          Continue;
      for J := 0 to High(FRows) do
        begin
          if not FRows[J].Lanes[I].Ok then
              Continue;
          Px := UiL(Ch) + 56 + (Log10(Max(1.0, Lane_Kbps(FRows[J].Lanes[I],
            FRunFrames, FFps))) - Log10(64)) / (Log10(8192) - Log10(64)) *
            ((UiR(Ch) - 16) - (UiL(Ch) + 56));
          Py := (UiB(Ch) - 34) - (FRows[J].Lanes[I].PsnrYuv - YMin) / Max(0.001, YMax - YMin) *
            ((UiB(Ch) - 34) - (UiT(Ch) + 16));
          D := Sqrt(Sqr(Px - X) + Sqr(Py - Y));

          if D < Best then
            begin
              Best := D;
              ASeries := I;
              ARow := J;
              Result := True;
            end;
        end;
    end;
end;

function TLabUi.MouseMove(const X, Y: Integer): Boolean;
var
  Changed: Boolean;
  S, R: Integer;
begin
  Changed := False;
  if FQpS.MouseMove(X, Y) then
      Changed := True;
  if FFramesS.MouseMove(X, Y) then
      Changed := True;
  if FGopS.MouseMove(X, Y) then
      Changed := True;
  if FSweepB.MouseMove(X, Y) then
      Changed := True;
  if FRunB.MouseMove(X, Y) then
      Changed := True;
  if FStopB.MouseMove(X, Y) then
      Changed := True;
  if FSaveB.MouseMove(X, Y) then
      Changed := True;
  if FTabs.MouseMove(X, Y) then
      Changed := True;

  R := -1;
  if FPage = lpLanes then
    begin
      if (X < FW * 0.60) and (Y > 210) then
          R := Trunc((Y - 214) / 62);
      if (R < 0) or (R > LANE_COUNT - 1) then
          R := -1;
    end;
  if R <> FHotRow then
    begin
      FHotRow := R;
      Changed := True;
    end;

  if FPage = lpCurves then
    begin
      if Nearest_Point(X, Y, S, R) then
        begin
          if (S <> FHotSeries) or (R <> FHotPoint) then
            begin
              FHotSeries := S;
              FHotPoint := R;
              Changed := True;
            end;
        end
      else if FHotPoint >= 0 then
        begin
          FHotPoint := -1;
          Changed := True;
        end;
      if UiHit(Chart_Rect, X, Y) then
        begin
          if (not FMouseInChart) or (Abs(FMouseX - X) > 0) then
              Changed := True;
          FMouseInChart := True;
          FMouseX := X;
          FMouseY := Y;
        end
      else if FMouseInChart then
        begin
          FMouseInChart := False;
          Changed := True;
        end;
      { Legend rows toggle on click, so hovering them has to be visible too. }
      if UiHit(UiRect(FW - 372, 186, FW - 28, 186 + 32 + LANE_COUNT * 26), X, Y) then
        begin
          S := Trunc((Y - (186 + 32)) / 26);
          if (S >= 0) and (S <= LANE_COUNT - 1) then
            begin
              if S <> FHotSeries then
                  Changed := True;
              FHotSeries := S;
            end;
        end;
    end;

  Result := Changed;
  if Changed then
      Refresh;
end;

function TLabUi.MouseDown(const X, Y: Integer): Boolean;
var
  S, R: Integer;
  Rc: TDERect;
begin
  Result := False;
  if FQpS.MouseDown(X, Y) or FFramesS.MouseDown(X, Y) or FGopS.MouseDown(X, Y) or
    FSweepB.MouseDown(X, Y) or FRunB.MouseDown(X, Y) or FStopB.MouseDown(X, Y) or
    FSaveB.MouseDown(X, Y) or FTabs.MouseDown(X, Y) then
      Exit(True);

  if FPage = lpLanes then
    begin
      if (X < FW * 0.60) and (Y > 210) then
        begin
          R := Trunc((Y - 214) / 62);
          if (R >= 0) and (R <= LANE_COUNT - 1) then
            begin
              FSelLane := R;
              Refresh;
              Exit(True);
            end;
        end;
    end;

  if FPage = lpCurves then
    begin
      { Legend click: hide or show a series. }
      Rc := UiRect(FW - 372, 186, FW - 28, 186 + 32 + LANE_COUNT * 26);
      if UiHit(Rc, X, Y) then
        begin
          S := Trunc((Y - (186 + 32)) / 26);
          if (S >= 0) and (S <= LANE_COUNT - 1) then
            begin
              FHidden[S] := not FHidden[S];
              Refresh;
              Exit(True);
            end;
        end;
      { Point click: select the lane and move the quantiser to that row. }
      if Nearest_Point(X, Y, S, R) then
        begin
          FSelLane := S;
          FQpS.Value := FRows[R].Qp;
          Refresh;
          Exit(True);
        end;
    end;

  if FPage = lpLog then
      Exit(True);
end;

function TLabUi.MouseUp(const X, Y: Integer): Boolean;
begin
  Result := FQpS.MouseUp(X, Y) or FFramesS.MouseUp(X, Y) or FGopS.MouseUp(X, Y) or
    FSweepB.MouseUp(X, Y) or FRunB.MouseUp(X, Y) or FStopB.MouseUp(X, Y) or
    FSaveB.MouseUp(X, Y) or FTabs.MouseUp(X, Y);
  Refresh;
end;

function TLabUi.MouseWheel(const X, Y, ADelta: Integer): Boolean;
begin
  Result := False;
  if FPage = lpCurves then
    begin
      if UiHit(Chart_Rect, X, Y) then
        begin
          if ADelta > 0 then
              FZoom := EnsureRange(FZoom * 1.25, 0.5, 6)
          else
              FZoom := EnsureRange(FZoom / 1.25, 0.5, 6);
          Refresh;
          Exit(True);
        end;
    end;
  if FPage = lpLog then
    begin
      if ADelta > 0 then
          FLogTop := Max(0, FLogTop - 3)
      else
          FLogTop := FLogTop + 3;
      Refresh;
      Exit(True);
    end;
end;

function TLabUi.KeyDown(var AKey: Word): Boolean;
begin
  Result := True;
  case AKey of
    VK_SPACE:
      if FState = lsRunning then
          Stop_Run
      else
          Start_Run;
    VK_ESCAPE:
      if FState = lsRunning then
          Stop_Run
      else
          Result := False;
    Ord('1'): begin FPage := lpLanes; FTabs.Index := 0; Refresh; end;
    Ord('2'): begin FPage := lpCurves; FTabs.Index := 1; Refresh; end;
    Ord('3'): begin FPage := lpLog; FTabs.Index := 2; Refresh; end;
    Ord('S'):
      begin
        { Saves whatever the page is showing, measured or not: the file and the
          window come from one raster, so a picture of a blank page is a blank
          page, not a save bug. }
        Save_Png(IncludeTrailingPathDelimiter(FDir) + 'lab_view.png');
        FMessage := 'saved ' + IncludeTrailingPathDelimiter(FDir) + 'lab_view.png';
        Refresh;
      end;
    VK_UP:
      if FPage = lpLanes then
        begin
          FSelLane := Max(0, FSelLane - 1);
          Refresh;
        end
      else if FPage = lpLog then
        begin
          FLogTop := Max(0, FLogTop - 1);
          Refresh;
        end;
    VK_DOWN:
      if FPage = lpLanes then
        begin
          FSelLane := Min(LANE_COUNT - 1, FSelLane + 1);
          Refresh;
        end
      else if FPage = lpLog then
        begin
          FLogTop := FLogTop + 1;
          Refresh;
        end;
    VK_LEFT: begin FQpS.Nudge(-1); Refresh; end;
    VK_RIGHT: begin FQpS.Nudge(1); Refresh; end;
  else
    Result := False;
  end;
end;

{ --- run control --------------------------------------------------------- }

procedure TLabUi.Start_Run;
var
  Qps: array [0 .. 6] of Integer;
  Sweep_Word: string;
  I: Integer;
begin
  Recover_Worker;
  if FState = lsRunning then
      Exit;
  { A new run replaces the numbers instead of appending to them. }
  SetLength(FRows, 0);
  FBdrOk[0] := False;
  FBdrOk[1] := False;
  FState := lsRunning;
  FStale := False;
  FMessage := '';
  FStage := 'starting';
  FStageNo := 0;
  FElapsedMs := 0;
  FHotPoint := -1;
  FLog.Add('');
  if FSweepB.Toggled then
      Sweep_Word := 'on'
  else
      Sweep_Word := 'off';
  FLog.Add(Format('=== RUN  QP %d  %d frames  GOP %d  sweep %s',
    [Round(FQpS.Value), Round(FFramesS.Value), Round(FGopS.Value), Sweep_Word]));

  Qps[0] := 16;
  Qps[1] := 20;
  Qps[2] := 24;
  Qps[3] := 28;
  Qps[4] := 32;
  Qps[5] := 36;
  Qps[6] := Round(FQpS.Value);

  FWorker := TLabWorker.Create(Self, FDir, 480, 272, FFps,
    Round(FFramesS.Value), Round(FQpS.Value), Round(FGopS.Value), Qps,
    FSweepB.Toggled);
  FWorker.Start;
  Refresh;
end;

procedure TLabUi.Stop_Run;
begin
  if (FWorker <> nil) and (FState = lsRunning) then
    begin
      FWorker.Ask_Cancel;
      FStage := 'stopping after the current lane';
      Refresh;
    end;
end;

procedure TLabUi.Publish_Stage(const AText: string; const ANo, ATotal: Integer;
  const AElapsed: Int64);
begin
  FStage := AText;
  FStageNo := ANo;
  FStageTotal := Max(1, ATotal);
  FElapsedMs := AElapsed;
  FLog.Add(Format('  %5.1f s  %s', [AElapsed / 1000, AText]));
  Refresh;
end;

procedure TLabUi.Publish_Render_Done(const ARenderMs: Int64; const AFrontEnd: Double;
  const AElapsed: Int64);
begin
  FRenderMs := ARenderMs;
  FFrontEnd := AFrontEnd;
  FElapsedMs := AElapsed;
  Refresh;
end;

procedure TLabUi.Publish_Main_Pass(const ALanes: array of TLaneResult;
  const ALab: TRenderEncodeLab; const ARenderMs: Int64; const AFrontEnd: Double;
  const AElapsed: Int64);
var
  I: Integer;
begin
  for I := 0 to LANE_COUNT - 1 do
    begin
      FLanes[I] := ALanes[I];
      if FPrev[I] <> nil then
          FPrev[I].Free;
      FPrev[I] := nil;
      if (ALab.Preview(I) <> nil) and (ALab.Preview(I).Width > 0) then
          FPrev[I] := ALab.Preview(I).Clone;
    end;
  FRenderMs := ARenderMs;
  FRunFrames := ALab.Frames;
  FRunW := ALab.W;
  FRunH := ALab.H;
  FFrontEnd := AFrontEnd;
  FElapsedMs := AElapsed;
  FHasRun := True;
  FLog.Add(Format('  lanes measured in %.1f s', [AElapsed / 1000]));
  Refresh;
end;

procedure TLabUi.Publish_Row(const ARow: TSweepRow; const AIndex, ATotal: Integer;
  const AElapsed: Int64);
var
  I, J: Integer;
  Ok: Integer;
begin
  SetLength(FRows, Length(FRows) + 1);
  FRows[High(FRows)] := ARow;
  Ok := 0;
  for I := 0 to LANE_COUNT - 1 do
      if ARow.Lanes[I].Ok then
          Inc(Ok);
  FLog.Add(Format('  QP %2d  %d/%d lanes ok', [ARow.Qp, Ok, LANE_COUNT]));
  for J := 0 to LANE_COUNT - 1 do
      FLog.Add(Format('      %-11s %8s KB  enc %5d ms  dec %4d ms  %.2f dB',
        [ARow.Lanes[J].Id, FormatFloat('0.0', ARow.Lanes[J].Bytes / 1024),
         ARow.Lanes[J].EncodeMs, ARow.Lanes[J].DecodeMs, ARow.Lanes[J].PsnrYuv]));
  Recompute_Bdr;
  FElapsedMs := AElapsed;
  Refresh;
end;

procedure TLabUi.Publish_Finish(const AState: TLabState; const AMsg: string;
  const AElapsed: Int64);
begin
  FState := AState;
  FElapsedMs := AElapsed;
  FMessage := AMsg;
  FStage := 'idle';
  FStageNo := 0;
  if AState = lsDone then
      FLog.Add(Format('=== done in %.1f s', [AElapsed / 1000]))
  else if AState = lsCancelled then
      FLog.Add('=== stopped')
  else if AState = lsFailed then
      FLog.Add('=== failed: ' + AMsg);
  Refresh;
end;

end.
