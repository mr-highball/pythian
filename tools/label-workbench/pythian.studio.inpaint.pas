(*
MIT License

Copyright (c) 2026 mr-highball

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*)
unit pythian.studio.inpaint;

{$mode delphi}
{$H+}
{$modeswitch externalclass}
{$modeswitch asyncprocedures}

interface

uses
  JS,
  Web,
  pythian.studio.voxel3d;

type
  TInpaintFetchFunc = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TInpaintJobSubmittedProc = procedure(const AJobId: String) of object;
  TInpaintSwitchJobProc = procedure(const AJobId: String) of object;
  TInpaintToastProc = procedure(const AMsg: String; const AIsError: Boolean) of object;

  { Dedicated Pure-Pascal Multi-Track Guided Inpainting Studio:
    - Reuses TStudioVoxelLattice3D docked right near the top with live selection cage,
      per-track mute dimming, playhead curtain, and 3D git-blame coloring.
    - 6-Track DAW Explorer & Live Web Audio Stem Mixer (Mute, Solo, Gain, Scrub, Loop Sel,
      Zoom In/Out/Fit/Full, Ctrl+Wheel zoom, Overview Minimap, Stem Waveforms + Piano Roll).
    - Non-destructive versioned WFC Guided Inpainting (depth up to 24) with true Git-Blame
      per track/bar AND surgical per-edit / per-track / snapshot non-destructive Revert! }
  TStudioInpaintWorkbench = class
  private
    type
      TInpaintEventProc = reference to procedure(AE: TJSEvent);

      TBlameSpanRec = record
        StartCell, EndCell: Integer;
        StartFrame, EndFrame: Double;
        StartSec, EndSec: Double;
        StartBar, EndBar: Integer;
        RevIndex: Integer;
        JobId, ParentJobId, OpKind, LabelText: String;
        Seed: Integer;
        ColorIndex: Integer;
        CanRevert: Boolean;
      end;

      TBlameSpanList = array of TBlameSpanRec;

      TPartTrackState = record
        Muted: Boolean;
        Solo: Boolean;
        Gain: Double;
        TargetPaint: Boolean;
        Patch: String;
        Name: String;
        WavBytes: Double;
        AudioBuf: JSValue;
        Peaks: array of Double;  // 256 normalized waveform envelope bins
        Loaded: Boolean;
        Loading: Boolean;
        BlameSpans: TBlameSpanList;
      end;

      TDragKind = (dkNone, dkSelect, dkHandleL, dkHandleR, dkScrub, dkMinimapPan);

    var
      FFetch: TInpaintFetchFunc;
      FOnJobSubmitted: TInpaintJobSubmittedProc;
      FOnSwitchJob: TInpaintSwitchJobProc;
      FOnToast: TInpaintToastProc;

      FVoxel: TStudioVoxelLattice3D;
      FData: TJSObject;
      FJobId: String;
      FVisible: Boolean;
      FLoading: Boolean;
      FSubmitting: Boolean;
      FPendingJobId: String;

      // Timeline & zoom viewport (in seconds)
      FDurationSec: Double;
      FMusicFrames: Double;
      FSampleRate: Double;
      FBpm: Integer;
      FBarCount: Integer;
      FViewStartSec: Double;
      FViewEndSec: Double;
      FSelStartSec: Double;
      FSelEndSec: Double;
      FSnapMode: String;          // 'bar' | 'half' | 'beat' | 'step'
      FLoopSelection: Boolean;
      FShowBlame: Boolean;
      FVoxelExpanded: Boolean;
      FHasStems: Boolean;

      // Per-part tracks & Web Audio 6-stem engine
      FTracks: array[0..5] of TPartTrackState;
      FAudioCtx: JSValue;
      FMasterGainNode: JSValue;
      FGainNodes: array[0..5] of JSValue;
      FActiveSources: array[0..5] of JSValue;
      FMasterFallbackBuf: JSValue;
      FMasterFallbackSrc: JSValue;
      FMasterFallbackGain: JSValue;
      FIsPlaying: Boolean;
      FPlayOffsetSec: Double;
      FPlayStartedCtxTime: Double;
      FAudioLoadGen: Integer;
      FStemsLoadedCount: Integer;

      // Canvas interaction state
      FDragKind: TDragKind;
      FDragAnchorSec: Double;
      FDragOrigStartSec: Double;
      FDragOrigEndSec: Double;
      FHoverPart: Integer;
      FHoverSpanIdx: Integer;
      FSelectedBlamePart: Integer;
      FSelectedBlameSpanIdx: Integer;
      FRafId: NativeInt;
      FLastRafMs: Double;
      FNeedsRedraw: Boolean;

    procedure BindDom;
    procedure EnsureVoxel;
    procedure EnsureAudioCtx;
    procedure StopAudioSources(const AKeepOffset: Boolean);
    procedure StartPlaybackFrom(const AOffsetSec: Double);
    procedure TogglePlay;
    procedure SeekToSec(const ASec: Double; const ARestartIfPlaying: Boolean = True);
    procedure UpdateAudioGains;
    procedure LoadAllStemBuffers(const AJobId: String; const AGen: Integer); async;
    procedure FetchOneStem(const AJobId: String; const APart, AGen: Integer); async;
    procedure ExtractWaveformPeaks(const APart: Integer; const AAudioBuf: JSValue);
    function CurrentPlaySec: Double;
    procedure StartRaf;
    procedure StopRaf;
    procedure OnRaf(ATimeMs: Double);

    // Coordinate & snapping math
    function SnapSec(const ASec: Double; const ARoundUp: Boolean = False): Double;
    function SecToX(const ASec, ACanvasW: Double): Double;
    function XToSec(const AX, ACanvasW: Double): Double;
    function SecToCellIndex(const ASec: Double): Integer;
    function SecToBarIndex(const ASec: Double): Integer;
    function BarStartSec(const ABarIdx: Integer): Double;
    function BarEndSec(const ABarIdx: Integer): Double;
    procedure ZoomAround(const AFactor, ACenterSec: Double);
    procedure FitSelection;
    procedure ResetZoomFull;
    procedure SyncVoxelState;

    // Rendering
    procedure RenderAll;
    procedure RenderTrackHeaders;
    procedure RenderMinimap;
    procedure RenderTracksCanvas;
    procedure RenderSelectionSummary;
    procedure RenderBlameInspector;
    procedure RenderHistoryTree;
    procedure UpdateTransportHud;
    procedure UpdateVoxelHudButtons;

    // Voxel callbacks
    procedure HandleVoxelHud(const AHud: TVoxelHudSnapshot);
    procedure HandleVoxelSeek(const ATimeSec: Double);
    procedure HandleVoxelSelect(const ASel: TVoxelSelection);

    // Canvas pointer/wheel handlers
    procedure HandleTracksPointerDown(AE: TJSEvent);
    procedure HandleTracksPointerMove(AE: TJSEvent);
    procedure HandleTracksPointerUp(AE: TJSEvent);
    procedure HandleTracksWheel(AE: TJSEvent);
    procedure HandleMinimapPointer(AE: TJSEvent);

    // Guided Inpaint action
    procedure SubmitGuidedInpaint; async;
    procedure SetPanelStatus(const AMsg: String; const AIsError: Boolean = False; const ABusy: Boolean = False);
  public
    constructor Create(const AFetch: TInpaintFetchFunc;
      const AOnJobSubmitted: TInpaintJobSubmittedProc;
      const AOnSwitchJob: TInpaintSwitchJobProc;
      const AOnToast: TInpaintToastProc);
    procedure OpenJob(const AJobId: String; const AForceReload: Boolean = False); async;
    procedure SubmitSurgicalRevert(const ASourceJobId, ARevertedJobId, AMode, ALabel: String;
      const AStartFrame, AEndFrame: Double; const AStartBar, AEndBar: Integer;
      const AParts: array of Boolean); async;
    procedure SetVisible(const AVisible: Boolean);
    procedure PauseAudio;
    procedure NotifyExternalJobCompleted(const AJobId: String);
    property ActiveJobId: String read FJobId;
    property PendingJobId: String read FPendingJobId;
  end;

implementation

uses
  SysUtils,
  StrUtils,
  Math;

const
  CRulerHeight = 36;
  CLaneHeight = 62;
  CPartLabels: array[0..5] of String = ('Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat');
  CPartColors: array[0..5] of String = ('#22d3ee', '#a78bfa', '#f59e0b', '#34d399', '#fb7185', '#38bdf8');
  CBlamePalette: array[0..7] of String = (
    '#64748b', // 0: v0 original
    '#e879f9', // 1: magenta
    '#facc15', // 2: gold
    '#34d399', // 3: emerald
    '#fb923c', // 4: orange
    '#fb7185', // 5: rose
    '#22d3ee', // 6: cyan
    '#a78bfa'  // 7: violet
  );
  CNoteNames: array[0..11] of String = ('C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B');

function El(const AId: String): TJSHTMLElement;
begin
  Result := TJSHTMLElement(document.getElementById(AId));
end;

function InpEl(const AId: String): TJSHTMLInputElement;
begin
  Result := TJSHTMLInputElement(document.getElementById(AId));
end;

function SelEl(const AId: String): TJSHTMLSelectElement;
begin
  Result := TJSHTMLSelectElement(document.getElementById(AId));
end;

function CvsEl(const AId: String): TJSHTMLCanvasElement;
begin
  Result := TJSHTMLCanvasElement(document.getElementById(AId));
end;

procedure SetCls(const AE: TJSHTMLElement; const ACls: String; const AOn: Boolean);
begin
  if AE = nil then Exit;
  if AOn then AE.classList.add(ACls) else AE.classList.remove(ACls);
end;

function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
var V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isString(V) then Result := String(V) else Result := ADef;
end;

function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0.0): Double;
var V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isNumber(V) then Result := Double(V) else Result := ADef;
end;

function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
var V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isBoolean(V) then Result := Boolean(V) else Result := ADef;
end;

function JArr(const AObj: TJSObject; const AKey: String): TJSArray;
var V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isArray(V) then Result := TJSArray(V) else Result := nil;
end;

function JObj(const AObj: TJSObject; const AKey: String): TJSObject;
var V: JSValue;
begin
  if AObj = nil then Exit(nil);
  V := AObj[AKey];
  if isObject(V) and (not isArray(V)) then Result := TJSObject(V) else Result := nil;
end;

function EscH(const S: String): String;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function MidiLbl(const AMidi: Integer): String;
begin
  if (AMidi < 0) or (AMidi > 127) then Exit('--');
  Result := CNoteNames[AMidi mod 12] + IntToStr((AMidi div 12) - 1);
end;

function FmtSecMs(const ASec: Double): String;
var
  LS: Double;
  LM, LI, LT: Integer;
begin
  LS := Max(0.0, ASec);
  LM := Trunc(LS) div 60;
  LI := Trunc(LS) mod 60;
  LT := Trunc((LS - Floor(LS)) * 10.0);
  Result := Format('%.2d:%.2d.%d', [LM, LI, LT]);
end;

function BlameColor(const AColorIdx: Integer): String;
begin
  if (AColorIdx <= 0) then Exit(CBlamePalette[0]);
  Result := CBlamePalette[((AColorIdx - 1) mod 7) + 1];
end;

function HexAlpha(const AHex: String; const AAlpha: Double): String;
var
  R, G, B: Integer;
begin
  if (Length(AHex) = 7) and (AHex[1] = '#') then
  begin
    R := StrToIntDef('$' + Copy(AHex, 2, 2), 34);
    G := StrToIntDef('$' + Copy(AHex, 4, 2), 211);
    B := StrToIntDef('$' + Copy(AHex, 6, 2), 238);
    Result := 'rgba(' + IntToStr(R) + ',' + IntToStr(G) + ',' + IntToStr(B) + ',' +
      FloatToStr(Round(AAlpha * 100.0) / 100.0) + ')';
  end
  else
    Result := 'rgba(34,211,238,0.25)';
end;

function MakeCanvasHiDpi(const ACvs: TJSHTMLCanvasElement; const AFixedH: Integer;
  out ACssW, ACssH: Double): TJSCanvasRenderingContext2D;
var
  LDpr: Double;
  LRect: TJSDOMRect;
  LPw, LPh: Integer;
begin
  Result := nil;
  if ACvs = nil then Exit;
  LRect := ACvs.getBoundingClientRect;
  ACssW := Max(280.0, LRect.width);
  if AFixedH > 0 then ACssH := Double(AFixedH)
  else ACssH := Max(40.0, LRect.height);
  LDpr := window.devicePixelRatio;
  if (LDpr < 1.0) or (LDpr > 3.0) then LDpr := 1.0;
  LPw := Round(ACssW * LDpr);
  LPh := Round(ACssH * LDpr);
  if (ACvs.width <> LPw) or (ACvs.height <> LPh) then
  begin
    ACvs.width := LPw;
    ACvs.height := LPh;
  end;
  Result := TJSCanvasRenderingContext2D(ACvs.getContext('2d'));
  if Result <> nil then
    Result.setTransform(LDpr, 0, 0, LDpr, 0, 0);
end;

constructor TStudioInpaintWorkbench.Create(const AFetch: TInpaintFetchFunc;
  const AOnJobSubmitted: TInpaintJobSubmittedProc;
  const AOnSwitchJob: TInpaintSwitchJobProc;
  const AOnToast: TInpaintToastProc);
var
  I: Integer;
begin
  inherited Create;
  FFetch := AFetch;
  FOnJobSubmitted := AOnJobSubmitted;
  FOnSwitchJob := AOnSwitchJob;
  FOnToast := AOnToast;

  FDurationSec := 32.0;
  FMusicFrames := 32.0 * 48000.0;
  FSampleRate := 48000.0;
  FBpm := 116;
  FBarCount := 16;
  FViewStartSec := 0.0;
  FViewEndSec := 32.0;
  FSelStartSec := 0.0;
  FSelEndSec := 8.0;
  FSnapMode := 'bar';
  FLoopSelection := True;
  FShowBlame := True;
  FVoxelExpanded := False;
  FHasStems := True;
  FHoverPart := -1;
  FHoverSpanIdx := -1;
  FSelectedBlamePart := -1;
  FSelectedBlameSpanIdx := -1;

  FAudioCtx := nil;
  FMasterGainNode := nil;
  FMasterFallbackBuf := nil;
  FMasterFallbackSrc := nil;
  FMasterFallbackGain := nil;
  for I := 0 to 5 do
  begin
    FGainNodes[I] := nil;
    FActiveSources[I] := nil;
    FTracks[I].Name := CPartLabels[I];
    FTracks[I].Gain := 1.0;
    FTracks[I].Muted := False;
    FTracks[I].Solo := False;
    FTracks[I].TargetPaint := (I = 2); // Default Lead armed for quick guided inpaint
    FTracks[I].Loaded := False;
    FTracks[I].Loading := False;
  end;

  BindDom;
end;

procedure TStudioInpaintWorkbench.BindDom;
  procedure OnClick(const AId: String; const AFn: TInpaintEventProc);
  var LE: TJSElement;
  begin
    LE := El(AId);
    if LE = nil then Exit;
    asm
      LE.addEventListener('click', AFn);
    end;
  end;
  procedure OnEvt(const AE: TJSElement; const AName: String; const AFn: TInpaintEventProc);
  begin
    if AE = nil then Exit;
    asm
      AE.addEventListener(AName, AFn);
    end;
  end;
var
  LCvs, LMm: TJSHTMLCanvasElement;
  LInp: TJSHTMLInputElement;
  LSel: TJSHTMLSelectElement;
  LRange: TJSHTMLInputElement;
begin
  // Reused 3D Voxel HUD buttons
  OnClick('btn-inp-vox-g1', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleStratum(1); UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-g2', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleStratum(2); UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-g3', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleStratum(3); UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-g4', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleStratum(4); UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-explode', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleExplode; UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-blame', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleBlameOverlay; UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-mode', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleDragMode; UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-follow', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ToggleFollowPlayhead; UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-reset', procedure(AE: TJSEvent)
  begin
    EnsureVoxel;
    if FVoxel <> nil then begin FVoxel.ResetCamera; UpdateVoxelHudButtons; end;
  end);
  OnClick('btn-inp-vox-expand', procedure(AE: TJSEvent)
  var LW: TJSHTMLElement;
  begin
    FVoxelExpanded := not FVoxelExpanded;
    LW := El('inpaint-voxel-wrap');
    SetCls(LW, 'is-expanded', FVoxelExpanded);
    SetCls(El('btn-inp-vox-expand'), 'active', FVoxelExpanded);
    if El('btn-inp-vox-expand') <> nil then
      El('btn-inp-vox-expand').textContent := IfThen(FVoxelExpanded, 'Compact 3D', 'Expand 3D');
    if FVoxel <> nil then FVoxel.Render;
  end);

  // Transport & Zoom Toolbar
  OnClick('btn-inp-play', procedure(AE: TJSEvent) begin TogglePlay; end);
  OnClick('btn-inp-stop', procedure(AE: TJSEvent)
  begin
    StopAudioSources(False);
    FPlayOffsetSec := IfThen(FLoopSelection, FSelStartSec, 0.0);
    if FVoxel <> nil then FVoxel.UpdatePlayback(FPlayOffsetSec, False);
    UpdateTransportHud;
    FNeedsRedraw := True;
  end);
  OnClick('btn-inp-loop', procedure(AE: TJSEvent)
  begin
    FLoopSelection := not FLoopSelection;
    SetCls(El('btn-inp-loop'), 'active', FLoopSelection);
  end);
  OnClick('btn-inp-prev-bar', procedure(AE: TJSEvent)
  var LB: Integer;
  begin
    LB := Max(0, SecToBarIndex(CurrentPlaySec) - 1);
    SeekToSec(BarStartSec(LB), FIsPlaying);
  end);
  OnClick('btn-inp-next-bar', procedure(AE: TJSEvent)
  var LB: Integer;
  begin
    LB := Min(Max(0, FBarCount - 1), SecToBarIndex(CurrentPlaySec) + 1);
    SeekToSec(BarStartSec(LB), FIsPlaying);
  end);
  OnClick('btn-inp-zoom-out', procedure(AE: TJSEvent)
  begin
    ZoomAround(1.5, 0.5 * (FViewStartSec + FViewEndSec));
  end);
  OnClick('btn-inp-zoom-in', procedure(AE: TJSEvent)
  begin
    ZoomAround(0.66, 0.5 * (FViewStartSec + FViewEndSec));
  end);
  OnClick('btn-inp-zoom-fit', procedure(AE: TJSEvent) begin FitSelection; end);
  OnClick('btn-inp-zoom-full', procedure(AE: TJSEvent) begin ResetZoomFull; end);
  OnClick('btn-inp-blame-toggle', procedure(AE: TJSEvent)
  begin
    FShowBlame := not FShowBlame;
    SetCls(El('btn-inp-blame-toggle'), 'active', FShowBlame);
    if FVoxel <> nil then
      FVoxel.SetBlameData(JArr(FData, 'blame_cells'), JArr(FData, 'commits'), FShowBlame);
    UpdateVoxelHudButtons;
    FNeedsRedraw := True;
  end);

  LSel := SelEl('inp-snap-select');
  OnEvt(LSel, 'change', procedure(AE: TJSEvent)
  begin
    FSnapMode := LSel.value;
  end);

  // Target Quick Presets
  OnClick('btn-inp-preset-lead', procedure(AE: TJSEvent)
  var I: Integer;
  begin
    for I := 0 to 5 do FTracks[I].TargetPaint := (I = 2);
    RenderTrackHeaders; RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end);
  OnClick('btn-inp-preset-chords', procedure(AE: TJSEvent)
  var I: Integer;
  begin
    for I := 0 to 5 do FTracks[I].TargetPaint := (I = 1);
    RenderTrackHeaders; RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end);
  OnClick('btn-inp-preset-rhythm', procedure(AE: TJSEvent)
  var I: Integer;
  begin
    for I := 0 to 5 do FTracks[I].TargetPaint := (I = 0) or (I >= 3);
    RenderTrackHeaders; RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end);
  OnClick('btn-inp-preset-melodic', procedure(AE: TJSEvent)
  var I: Integer;
  begin
    for I := 0 to 5 do FTracks[I].TargetPaint := (I <= 2);
    RenderTrackHeaders; RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end);
  OnClick('btn-inp-preset-all', procedure(AE: TJSEvent)
  var I: Integer;
  begin
    for I := 0 to 5 do FTracks[I].TargetPaint := True;
    RenderTrackHeaders; RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end);

  // Seed reroll & Guidance sliders
  OnClick('btn-inp-seed-reroll', procedure(AE: TJSEvent)
  var LI: TJSHTMLInputElement;
  begin
    LI := InpEl('inp-seed');
    if LI <> nil then LI.value := IntToStr(1000 + Random(899999));
  end);

  LRange := InpEl('inp-activity');
  OnEvt(LRange, 'input', procedure(AE: TJSEvent)
  var LV: Integer; LRhy: TJSHTMLInputElement;
  begin
    LV := StrToIntDef(LRange.value, 0);
    if El('inp-activity-val') <> nil then
      El('inp-activity-val').textContent := IfThen(LV > 0, '+' + IntToStr(LV), IntToStr(LV));
    if LV <> 0 then
    begin
      LRhy := InpEl('inp-rhythm');
      if LRhy <> nil then LRhy.checked := True;
    end;
  end);

  LInp := InpEl('inp-tonic-bias');
  OnEvt(LInp, 'input', procedure(AE: TJSEvent)
  var LV: Integer; LHarm: TJSHTMLInputElement;
  begin
    LV := StrToIntDef(LInp.value, 0);
    if El('inp-tonic-val') <> nil then
      El('inp-tonic-val').textContent := IfThen(LV > 0, '+' + IntToStr(LV), IntToStr(LV));
    if LV <> 0 then
    begin
      LHarm := InpEl('inp-harmony');
      if LHarm <> nil then LHarm.checked := True;
    end;
  end);

  OnClick('btn-inp-run', procedure(AE: TJSEvent) begin SubmitGuidedInpaint; end);
  OnClick('btn-inp-refresh-history', procedure(AE: TJSEvent)
  begin
    if FJobId <> '' then OpenJob(FJobId, True);
  end);
  OnClick('btn-inp-compare-v0', procedure(AE: TJSEvent)
  var LRootId: String;
  begin
    LRootId := JStr(FData, 'root_job_id', '');
    if (LRootId <> '') and (LRootId <> FJobId) then
    begin
      if Assigned(FOnSwitchJob) then FOnSwitchJob(LRootId)
      else OpenJob(LRootId, True);
    end;
  end);

  // Canvas interactions
  LCvs := CvsEl('inpaint-tracks-canvas');
  OnEvt(LCvs, 'pointerdown', @HandleTracksPointerDown);
  OnEvt(LCvs, 'pointermove', @HandleTracksPointerMove);
  OnEvt(LCvs, 'pointerup', @HandleTracksPointerUp);
  OnEvt(LCvs, 'pointercancel', @HandleTracksPointerUp);
  OnEvt(LCvs, 'wheel', @HandleTracksWheel);

  LMm := CvsEl('inpaint-minimap-canvas');
  OnEvt(LMm, 'pointerdown', @HandleMinimapPointer);
  OnEvt(LMm, 'pointermove', @HandleMinimapPointer);
  OnEvt(LMm, 'pointerup', procedure(AE: TJSEvent)
  begin
    if FDragKind = dkMinimapPan then FDragKind := dkNone;
  end);

  // Spacebar play/pause when Inpaint tab is visible and not typing in an input
  asm
    var self = this;
    document.addEventListener('keydown', function(e) {
      if (!self.FVisible || !e) return;
      var tag = (e.target && e.target.tagName) ? e.target.tagName.toLowerCase() : '';
      if (tag === 'input' || tag === 'textarea' || tag === 'select') return;
      if (e.code === 'Space') {
        e.preventDefault();
        self.TogglePlay();
      } else if (e.key === '=' || e.key === '+') {
        self.ZoomAround(0.7, 0.5 * (self.FViewStartSec + self.FViewEndSec));
      } else if (e.key === '-') {
        self.ZoomAround(1.4, 0.5 * (self.FViewStartSec + self.FViewEndSec));
      }
    });
    window.addEventListener('resize', function() {
      if (self.FVisible) {
        self.FNeedsRedraw = true;
        if (self.FVoxel) self.FVoxel.Render();
      }
    });
  end;
end;

procedure TStudioInpaintWorkbench.EnsureVoxel;
var
  LCvs: TJSHTMLCanvasElement;
begin
  if FVoxel <> nil then Exit;
  LCvs := CvsEl('inpaint-voxel-canvas');
  if LCvs = nil then Exit;
  FVoxel := TStudioVoxelLattice3D.Create(LCvs);
  FVoxel.OnHud := @HandleVoxelHud;
  FVoxel.OnSeek := @HandleVoxelSeek;
  FVoxel.OnSelect := @HandleVoxelSelect;
end;

procedure TStudioInpaintWorkbench.EnsureAudioCtx;
var
  I: Integer;
begin
  asm
    if (!this.FAudioCtx) {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (AC) {
        this.FAudioCtx = new AC();
        this.FMasterGainNode = this.FAudioCtx.createGain();
        this.FMasterGainNode.gain.value = 0.95;
        this.FMasterGainNode.connect(this.FAudioCtx.destination);
      }
    }
    if (this.FAudioCtx && this.FAudioCtx.state === 'suspended') {
      try { this.FAudioCtx.resume(); } catch (ex) {}
    }
  end;
  for I := 0 to 5 do
  begin
    asm
      if (this.FAudioCtx && !this.FGainNodes[I]) {
        var g = this.FAudioCtx.createGain();
        g.gain.value = 1.0;
        g.connect(this.FMasterGainNode);
        this.FGainNodes[I] = g;
      }
    end;
  end;
  asm
    if (this.FAudioCtx && !this.FMasterFallbackGain) {
      var mg = this.FAudioCtx.createGain();
      mg.gain.value = 1.0;
      mg.connect(this.FMasterGainNode);
      this.FMasterFallbackGain = mg;
    }
  end;
end;

procedure TStudioInpaintWorkbench.StopAudioSources(const AKeepOffset: Boolean);
var
  I: Integer;
  LCur: Double;
begin
  if AKeepOffset and FIsPlaying then
  begin
    LCur := CurrentPlaySec;
    FPlayOffsetSec := Max(0.0, Min(FDurationSec, LCur));
  end;
  FIsPlaying := False;
  for I := 0 to 5 do
  begin
    asm
      if (this.FActiveSources[I]) {
        try { this.FActiveSources[I].stop(); } catch (e) {}
        try { this.FActiveSources[I].disconnect(); } catch (e) {}
        this.FActiveSources[I] = null;
      }
    end;
  end;
  asm
    if (this.FMasterFallbackSrc) {
      try { this.FMasterFallbackSrc.stop(); } catch (e) {}
      try { this.FMasterFallbackSrc.disconnect(); } catch (e) {}
      this.FMasterFallbackSrc = null;
    }
  end;
end;

procedure TStudioInpaintWorkbench.UpdateAudioGains;
var
  I: Integer;
  LAnySolo: Boolean;
  LGain: Double;
  LUseStems: Boolean;
begin
  LAnySolo := False;
  for I := 0 to 5 do
    if FTracks[I].Solo then LAnySolo := True;

  LUseStems := FHasStems and (FStemsLoadedCount > 0);
  for I := 0 to 5 do
  begin
    if FTracks[I].Muted or (LAnySolo and (not FTracks[I].Solo)) then
      LGain := 0.0
    else
      LGain := FTracks[I].Gain;
    asm
      if (this.FGainNodes[I] && this.FAudioCtx) {
        this.FGainNodes[I].gain.setTargetAtTime(LUseStems ? LGain : 0.0, this.FAudioCtx.currentTime, 0.012);
      }
    end;
  end;
  asm
    if (this.FMasterFallbackGain && this.FAudioCtx) {
      this.FMasterFallbackGain.gain.setTargetAtTime(LUseStems ? 0.0 : 1.0, this.FAudioCtx.currentTime, 0.015);
    }
  end;
  SyncVoxelState;
end;

procedure TStudioInpaintWorkbench.StartPlaybackFrom(const AOffsetSec: Double);
var
  I: Integer;
  LOff: Double;
  LAnyLoaded: Boolean;
begin
  EnsureAudioCtx;
  StopAudioSources(False);
  LOff := Max(0.0, Min(Max(0.0, FDurationSec - 0.02), AOffsetSec));
  FPlayOffsetSec := LOff;

  LAnyLoaded := False;
  for I := 0 to 5 do
    if FTracks[I].Loaded then LAnyLoaded := True;
  if (not LAnyLoaded) and (FMasterFallbackBuf = nil) then
  begin
    if Assigned(FOnToast) then
      FOnToast('Still loading stem audio buffers — one second…', False);
    Exit;
  end;

  UpdateAudioGains;
  asm
    var now = this.FAudioCtx ? this.FAudioCtx.currentTime : 0;
    this.FPlayStartedCtxTime = now;
  end;

  if LAnyLoaded then
  begin
    for I := 0 to 5 do
    begin
      if FTracks[I].Loaded then
      begin
        asm
          try {
            var src = this.FAudioCtx.createBufferSource();
            src.buffer = this.FTracks[I].AudioBuf;
            src.connect(this.FGainNodes[I]);
            src.start(0, LOff);
            this.FActiveSources[I] = src;
          } catch (e) {}
        end;
      end;
    end;
  end
  else if FMasterFallbackBuf <> nil then
  begin
    asm
      try {
        var msrc = this.FAudioCtx.createBufferSource();
        msrc.buffer = this.FMasterFallbackBuf;
        msrc.connect(this.FMasterFallbackGain);
        msrc.start(0, LOff);
        this.FMasterFallbackSrc = msrc;
      } catch (e) {}
    end;
  end;

  FIsPlaying := True;
  StartRaf;
  UpdateTransportHud;
end;

procedure TStudioInpaintWorkbench.TogglePlay;
var
  LStart: Double;
begin
  if FIsPlaying then
  begin
    StopAudioSources(True);
    if FVoxel <> nil then FVoxel.UpdatePlayback(FPlayOffsetSec, False);
    UpdateTransportHud;
    FNeedsRedraw := True;
  end
  else
  begin
    LStart := FPlayOffsetSec;
    if FLoopSelection and ((LStart < FSelStartSec - 0.05) or (LStart >= FSelEndSec - 0.05)) then
      LStart := FSelStartSec;
    StartPlaybackFrom(LStart);
  end;
end;

procedure TStudioInpaintWorkbench.SeekToSec(const ASec: Double; const ARestartIfPlaying: Boolean);
var
  LClamped: Double;
begin
  LClamped := Max(0.0, Min(FDurationSec, ASec));
  FPlayOffsetSec := LClamped;
  if FIsPlaying and ARestartIfPlaying then
    StartPlaybackFrom(LClamped)
  else
  begin
    if FVoxel <> nil then FVoxel.UpdatePlayback(LClamped, FIsPlaying);
    UpdateTransportHud;
    FNeedsRedraw := True;
  end;
end;

function TStudioInpaintWorkbench.CurrentPlaySec: Double;
var
  LCtxNow: Double;
begin
  if not FIsPlaying then Exit(FPlayOffsetSec);
  LCtxNow := 0.0;
  asm
    LCtxNow = this.FAudioCtx ? this.FAudioCtx.currentTime : 0;
  end;
  Result := FPlayOffsetSec + Max(0.0, LCtxNow - FPlayStartedCtxTime);
end;

procedure TStudioInpaintWorkbench.ExtractWaveformPeaks(const APart: Integer; const AAudioBuf: JSValue);
const
  CBins = 280;
var
  LPk: array of Double;
  I: Integer;
begin
  SetLength(LPk, CBins);
  for I := 0 to CBins - 1 do LPk[I] := 0.0;
  asm
    if (AAudioBuf && AAudioBuf.getChannelData && AAudioBuf.length > 0) {
      var ch0 = AAudioBuf.getChannelData(0);
      var ch1 = AAudioBuf.numberOfChannels > 1 ? AAudioBuf.getChannelData(1) : ch0;
      var len = ch0.length;
      var step = Math.max(1, Math.floor(len / CBins));
      var stride = Math.max(1, Math.floor(step / 64));
      var gMax = 0.001;
      for (var b = 0; b < CBins; b++) {
        var s0 = b * step;
        var s1 = Math.min(len, s0 + step);
        var mx = 0.0;
        for (var k = s0; k < s1; k += stride) {
          var v = Math.max(Math.abs(ch0[k]), Math.abs(ch1[k]));
          if (v > mx) mx = v;
        }
        LPk[b] = mx;
        if (mx > gMax) gMax = mx;
      }
      var inv = 1.0 / Math.max(0.08, gMax);
      for (var b2 = 0; b2 < CBins; b2++) LPk[b2] = Math.min(1.0, LPk[b2] * inv);
    }
  end;
  FTracks[APart].Peaks := LPk;
end;

function DecodeAudioBuf(const ACtx, AArrBuf: JSValue): TJSPromise;
begin
  Result := nil;
  asm
    if (ACtx && AArrBuf) {
      return ACtx.decodeAudioData(AArrBuf.slice(0));
    }
    return Promise.resolve(null);
  end;
end;

procedure TStudioInpaintWorkbench.FetchOneStem(const AJobId: String; const APart, AGen: Integer);
var
  LUrl: String;
  LResp: TJSResponse;
  LArrBuf, LDecBuf: JSValue;
  LI: Integer;
begin
  LUrl := '/api/studio/instrumental-audio?job=' + encodeURIComponent(AJobId) + '&part=' + IntToStr(APart);
  if APart < 6 then FTracks[APart].Loading := True;
  try
    LResp := await(TJSResponse, FFetch(LUrl, 'GET', ''));
    if (AGen <> FAudioLoadGen) or (not LResp.ok) then
    begin
      if APart < 6 then FTracks[APart].Loading := False;
      Exit;
    end;
    LArrBuf := await(JSValue, LResp.arrayBuffer);
    if AGen <> FAudioLoadGen then Exit;
    EnsureAudioCtx;
    LDecBuf := nil;
    if FAudioCtx <> nil then
      LDecBuf := await(JSValue, DecodeAudioBuf(FAudioCtx, LArrBuf));
    if (AGen <> FAudioLoadGen) or (LDecBuf = nil) then Exit;
    if APart = 6 then
    begin
      FMasterFallbackBuf := LDecBuf;
    end
    else
    begin
      FTracks[APart].AudioBuf := LDecBuf;
      FTracks[APart].Loaded := True;
      FTracks[APart].Loading := False;
      ExtractWaveformPeaks(APart, LDecBuf);
      Inc(FStemsLoadedCount);
      { If currently playing in fallback mode, seamlessly upgrade into live 6-stem playback }
      if FIsPlaying and (FStemsLoadedCount = 6) then
        StartPlaybackFrom(CurrentPlaySec);
    end;
    UpdateAudioGains;
    UpdateTransportHud;
    FNeedsRedraw := True;
  except
    on E: Exception do
    begin
      if APart < 6 then FTracks[APart].Loading := False;
      asm
        console.warn('[Pythian Inpaint] stem decode failed part=' + APart + ':', E);
      end;
    end;
  end;
  LI := APart;
  if LI >= 0 then FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.LoadAllStemBuffers(const AJobId: String; const AGen: Integer);
var
  I: Integer;
begin
  FStemsLoadedCount := 0;
  FMasterFallbackBuf := nil;
  for I := 0 to 5 do
  begin
    FTracks[I].AudioBuf := nil;
    FTracks[I].Loaded := False;
    FTracks[I].Loading := False;
    SetLength(FTracks[I].Peaks, 0);
  end;
  UpdateTransportHud;
  { Fetch stems sequentially (master fallback only if no stems) so single-threaded HTTP
    servers & mobile browsers decode reliably without 240 MB simultaneous RAM spikes! }
  if FHasStems then
  begin
    for I := 0 to 5 do
    begin
      if AGen <> FAudioLoadGen then Exit;
      if FTracks[I].WavBytes > 0 then
        await(JSValue, FetchOneStem(AJobId, I, AGen));
    end;
  end
  else
    await(JSValue, FetchOneStem(AJobId, 6, AGen));
end;

procedure TStudioInpaintWorkbench.StartRaf;
begin
  if FRafId <> 0 then Exit;
  FLastRafMs := 0.0;
  FRafId := window.requestAnimationFrame(@OnRaf);
end;

procedure TStudioInpaintWorkbench.StopRaf;
begin
  if FRafId <> 0 then
  begin
    window.cancelAnimationFrame(FRafId);
    FRafId := 0;
  end;
end;

procedure TStudioInpaintWorkbench.OnRaf(ATimeMs: Double);
var
  LDt, LCur: Double;
begin
  FRafId := 0;
  if not FVisible then Exit;
  if FLastRafMs > 0.0 then LDt := Max(0.001, Min(0.1, (ATimeMs - FLastRafMs) / 1000.0))
  else LDt := 0.016;
  FLastRafMs := ATimeMs;

  if FIsPlaying then
  begin
    LCur := CurrentPlaySec;
    if FLoopSelection and (FSelEndSec > FSelStartSec + 0.05) and (LCur >= FSelEndSec) then
    begin
      StartPlaybackFrom(FSelStartSec);
      LCur := FSelStartSec;
    end
    else if LCur >= FDurationSec then
    begin
      StopAudioSources(False);
      FPlayOffsetSec := IfThen(FLoopSelection, FSelStartSec, 0.0);
      LCur := FPlayOffsetSec;
    end;
    if FVoxel <> nil then FVoxel.UpdatePlayback(LCur, FIsPlaying);
    UpdateTransportHud;
    FNeedsRedraw := True;
  end;

  if FVoxel <> nil then
    FVoxel.Tick(LDt);

  if FNeedsRedraw then
  begin
    FNeedsRedraw := False;
    RenderMinimap;
    RenderTracksCanvas;
  end;

  if FIsPlaying or FVisible then
    FRafId := window.requestAnimationFrame(@OnRaf);
end;

function TStudioInpaintWorkbench.BarStartSec(const ABarIdx: Integer): Double;
var
  LBars: TJSArray;
  LB: Integer;
begin
  LBars := JArr(FData, 'bars');
  if (LBars <> nil) and (LBars.Length > 0) then
  begin
    LB := Max(0, Min(LBars.Length - 1, ABarIdx));
    Result := JNum(TJSObject(LBars[LB]), 'start_sec', (Double(LB) / Double(LBars.Length)) * FDurationSec);
  end
  else
    Result := (Double(Max(0, ABarIdx)) / Double(Max(1, FBarCount))) * FDurationSec;
end;

function TStudioInpaintWorkbench.BarEndSec(const ABarIdx: Integer): Double;
var
  LBars: TJSArray;
  LB: Integer;
begin
  LBars := JArr(FData, 'bars');
  if (LBars <> nil) and (LBars.Length > 0) then
  begin
    LB := Max(0, Min(LBars.Length - 1, ABarIdx));
    Result := JNum(TJSObject(LBars[LB]), 'end_sec', (Double(LB + 1) / Double(LBars.Length)) * FDurationSec);
  end
  else
    Result := (Double(Max(1, ABarIdx + 1)) / Double(Max(1, FBarCount))) * FDurationSec;
end;

function TStudioInpaintWorkbench.SecToBarIndex(const ASec: Double): Integer;
var
  LBars: TJSArray;
  I: Integer;
  LEnd: Double;
begin
  LBars := JArr(FData, 'bars');
  if (LBars <> nil) and (LBars.Length > 0) then
  begin
    for I := 0 to LBars.Length - 1 do
    begin
      LEnd := JNum(TJSObject(LBars[I]), 'end_sec', 0.0);
      if ASec < LEnd - 1e-4 then Exit(I);
    end;
    Exit(LBars.Length - 1);
  end;
  Result := Max(0, Min(Max(0, FBarCount - 1),
    Trunc((Max(0.0, ASec) / Max(0.1, FDurationSec)) * Double(Max(1, FBarCount)))));
end;

function TStudioInpaintWorkbench.SecToCellIndex(const ASec: Double): Integer;
var
  LScore: TJSObject;
  LCells: TJSArray;
  I: Integer;
  LS, LD: Double;
begin
  Result := 0;
  LScore := JObj(FData, 'score');
  LCells := JArr(LScore, 'cells');
  if (LCells = nil) or (LCells.Length = 0) then Exit;
  for I := 0 to LCells.Length - 1 do
  begin
    LS := JNum(TJSObject(LCells[I]), 'start_sec', 0.0);
    LD := JNum(TJSObject(LCells[I]), 'dur_sec', 0.25);
    if ASec < LS + LD - 1e-4 then Exit(I);
  end;
  Result := LCells.Length - 1;
end;

function TStudioInpaintWorkbench.SnapSec(const ASec: Double; const ARoundUp: Boolean): Double;
var
  LStep, LBarDur, LIdx: Double;
  LB: Integer;
begin
  if ASec <= 0.0 then Exit(0.0);
  if ASec >= FDurationSec then Exit(FDurationSec);
  if FSnapMode = 'bar' then
  begin
    LB := SecToBarIndex(ASec);
    if ARoundUp then Exit(BarEndSec(LB))
    else Exit(BarStartSec(LB));
  end;
  LBarDur := FDurationSec / Double(Max(1, FBarCount));
  if FSnapMode = 'half' then LStep := LBarDur * 0.5
  else if FSnapMode = 'beat' then LStep := LBarDur * 0.25
  else LStep := LBarDur * 0.125;
  if ARoundUp then LIdx := Ceil(ASec / Max(0.02, LStep))
  else LIdx := Floor(ASec / Max(0.02, LStep));
  Result := Max(0.0, Min(FDurationSec, LIdx * LStep));
end;

function TStudioInpaintWorkbench.SecToX(const ASec, ACanvasW: Double): Double;
var
  LSpan: Double;
begin
  LSpan := Max(0.2, FViewEndSec - FViewStartSec);
  Result := ((ASec - FViewStartSec) / LSpan) * ACanvasW;
end;

function TStudioInpaintWorkbench.XToSec(const AX, ACanvasW: Double): Double;
var
  LSpan: Double;
begin
  LSpan := Max(0.2, FViewEndSec - FViewStartSec);
  Result := Max(0.0, Min(FDurationSec, FViewStartSec + (AX / Max(1.0, ACanvasW)) * LSpan));
end;

procedure TStudioInpaintWorkbench.ZoomAround(const AFactor, ACenterSec: Double);
var
  LOldSpan, LNewSpan, LFrac, LNewS: Double;
begin
  LOldSpan := Max(0.5, FViewEndSec - FViewStartSec);
  LNewSpan := Max(1.5, Min(FDurationSec, LOldSpan * AFactor));
  LFrac := Max(0.0, Min(1.0, (ACenterSec - FViewStartSec) / LOldSpan));
  LNewS := ACenterSec - LFrac * LNewSpan;
  if LNewS < 0.0 then LNewS := 0.0;
  if LNewS + LNewSpan > FDurationSec then LNewS := Max(0.0, FDurationSec - LNewSpan);
  FViewStartSec := LNewS;
  FViewEndSec := Min(FDurationSec, LNewS + LNewSpan);
  UpdateTransportHud;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.FitSelection;
var
  LPad: Double;
begin
  LPad := Max(0.5, (FSelEndSec - FSelStartSec) * 0.14);
  FViewStartSec := Max(0.0, FSelStartSec - LPad);
  FViewEndSec := Min(FDurationSec, FSelEndSec + LPad);
  if FViewEndSec - FViewStartSec < 1.5 then
    FViewEndSec := Min(FDurationSec, FViewStartSec + 1.5);
  UpdateTransportHud;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.ResetZoomFull;
begin
  FViewStartSec := 0.0;
  FViewEndSec := FDurationSec;
  UpdateTransportHud;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.SyncVoxelState;
var
  LMuted, LTarget: array[0..5] of Boolean;
  LAnySolo: Boolean;
  I, LC0, LC1: Integer;
begin
  if FVoxel = nil then Exit;
  LAnySolo := False;
  for I := 0 to 5 do if FTracks[I].Solo then LAnySolo := True;
  for I := 0 to 5 do
  begin
    LMuted[I] := FTracks[I].Muted or (LAnySolo and (not FTracks[I].Solo));
    LTarget[I] := FTracks[I].TargetPaint;
  end;
  LC0 := SecToCellIndex(FSelStartSec + 0.005);
  LC1 := SecToCellIndex(Max(FSelStartSec + 0.01, FSelEndSec - 0.005));
  FVoxel.SetPartStates(LMuted, LTarget);
  FVoxel.SetHighlightRange(LC0, LC1);
end;

procedure TStudioInpaintWorkbench.HandleVoxelHud(const AHud: TVoxelHudSnapshot);
var
  LEl: TJSHTMLElement;
begin
  LEl := El('inp-vox-live-badge');
  if LEl <> nil then
    LEl.textContent := 'Bar ' + IntToStr(AHud.BarIndex + 1) + ' / ' + IntToStr(Max(1, AHud.BarCount)) +
      IfThen(AHud.HasLayer1 and (AHud.SectionLabel <> ''), ' · ' + AHud.SectionLabel, '') +
      ' · ' + IntToStr(AHud.BarBpm) + ' BPM' +
      IfThen(AHud.FeelLabel <> '', ' · ' + AHud.FeelLabel, '');
  UpdateVoxelHudButtons;
end;

procedure TStudioInpaintWorkbench.HandleVoxelSeek(const ATimeSec: Double);
begin
  SeekToSec(ATimeSec, FIsPlaying);
end;

procedure TStudioInpaintWorkbench.HandleVoxelSelect(const ASel: TVoxelSelection);
var
  LB, LSecStart, LSecEnd: Integer;
begin
  if ASel.Kind = vkNone then Exit;
  SeekToSec(ASel.TimeSec, FIsPlaying);
  if ASel.Kind = vkProdBar then
  begin
    LB := ASel.Index;
    FSelStartSec := BarStartSec(LB);
    FSelEndSec := BarEndSec(LB);
    RenderSelectionSummary;
    SyncVoxelState;
    FNeedsRedraw := True;
  end
  else if (ASel.Kind = vkSection) and (FVoxel <> nil) and
          FVoxel.GetSectionBarRange(ASel.Index, LSecStart, LSecEnd) then
  begin
    FSelStartSec := BarStartSec(LSecStart);
    FSelEndSec := BarEndSec(LSecEnd);
    RenderSelectionSummary;
    SyncVoxelState;
    FNeedsRedraw := True;
  end;
end;

procedure TStudioInpaintWorkbench.UpdateVoxelHudButtons;
begin
  if FVoxel = nil then Exit;
  SetCls(El('btn-inp-vox-g1'), 'active', FVoxel.Camera.ShowGraph1);
  SetCls(El('btn-inp-vox-g2'), 'active', FVoxel.Camera.ShowGraph2 and FVoxel.HasGraph2);
  SetCls(El('btn-inp-vox-g3'), 'active', FVoxel.Camera.ShowGraph3 and FVoxel.HasGraph3);
  SetCls(El('btn-inp-vox-g4'), 'active', FVoxel.ShowLayer1 and FVoxel.HasLayer1);
  SetCls(El('btn-inp-vox-explode'), 'active', FVoxel.Camera.TargetExplode01 > 0.5);
  SetCls(El('btn-inp-vox-blame'), 'active', FVoxel.ShowBlameOverlay);
  SetCls(El('btn-inp-vox-follow'), 'active', FVoxel.Camera.FollowPlayhead);
  if El('btn-inp-vox-mode') <> nil then
  begin
    SetCls(El('btn-inp-vox-mode'), 'active', FVoxel.DragMode = vdmPan);
    El('btn-inp-vox-mode').textContent := IfThen(FVoxel.DragMode = vdmPan, 'Drag', 'Orbit');
  end;
end;

procedure TStudioInpaintWorkbench.UpdateTransportHud;
var
  LCur, LZoomX: Double;
  LB: Integer;
  LPlayBtn: TJSHTMLElement;
  LAudioPill: TJSHTMLElement;
begin
  LCur := CurrentPlaySec;
  LB := SecToBarIndex(LCur) + 1;
  if El('inp-clock-readout') <> nil then
    El('inp-clock-readout').textContent := 'Bar ' + IntToStr(LB) + ' / ' + IntToStr(Max(1, FBarCount)) +
      ' · ' + FmtSecMs(LCur) + ' / ' + FmtSecMs(FDurationSec) + ' · ' + IntToStr(FBpm) + ' BPM';

  LZoomX := FDurationSec / Max(0.2, FViewEndSec - FViewStartSec);
  if El('inp-zoom-readout') <> nil then
    El('inp-zoom-readout').textContent := FloatToStr(Round(LZoomX * 10.0) / 10.0) + 'x';

  LPlayBtn := El('btn-inp-play');
  if LPlayBtn <> nil then
  begin
    SetCls(LPlayBtn, 'is-playing', FIsPlaying);
    LPlayBtn.innerHTML := IfThen(FIsPlaying,
      '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-pause"/></svg> Pause',
      '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-play"/></svg> Play');
  end;

  LAudioPill := El('inp-stem-status-pill');
  if LAudioPill <> nil then
  begin
    if FHasStems and (FStemsLoadedCount >= 6) then
      LAudioPill.textContent := '6 Live Stems Ready'
    else if FHasStems and (FStemsLoadedCount > 0) then
      LAudioPill.textContent := 'Stems ' + IntToStr(FStemsLoadedCount) + '/6…'
    else if FMasterFallbackBuf <> nil then
      LAudioPill.textContent := 'Master Audio Ready'
    else
      LAudioPill.textContent := 'Loading Stems…';
  end;
end;

procedure TStudioInpaintWorkbench.RenderTrackHeaders;
var
  LBox: TJSHTMLElement;
  I, LEditsCount, S: Integer;
  LRow, LBtnM, LBtnS, LBtnP, LBtnBlame: TJSHTMLElement;
  LGainInp: TJSHTMLInputElement;
  LLatestRev: Integer;
  LLatestCol: String;
  LAnySolo: Boolean;
begin
  LBox := El('inpaint-track-headers');
  if LBox = nil then Exit;
  LBox.innerHTML := '';

  LAnySolo := False;
  for I := 0 to 5 do if FTracks[I].Solo then LAnySolo := True;

  for I := 0 to 5 do
  begin
    LEditsCount := 0;
    LLatestRev := 0;
    LLatestCol := CBlamePalette[0];
    for S := 0 to High(FTracks[I].BlameSpans) do
      if FTracks[I].BlameSpans[S].RevIndex > 0 then
      begin
        Inc(LEditsCount);
        if FTracks[I].BlameSpans[S].RevIndex > LLatestRev then
        begin
          LLatestRev := FTracks[I].BlameSpans[S].RevIndex;
          LLatestCol := BlameColor(FTracks[I].BlameSpans[S].ColorIndex);
        end;
      end;

    LRow := TJSHTMLElement(document.createElement('div'));
    LRow.className := 'inp-track-hdr' +
      IfThen(FTracks[I].TargetPaint, ' is-targeted', '') +
      IfThen(FTracks[I].Muted or (LAnySolo and (not FTracks[I].Solo)), ' is-muted', '');
    LRow.style.setProperty('--track-accent', CPartColors[I]);

    LRow.innerHTML :=
      '<div class="inp-hdr-top">' +
        '<div class="inp-hdr-name-wrap">' +
          '<span class="inp-hdr-dot" style="background:' + CPartColors[I] + '"></span>' +
          '<strong class="inp-hdr-name">' + EscH(FTracks[I].Name) + '</strong>' +
          '<span class="inp-hdr-patch" title="' + EscH(FTracks[I].Patch) + '">' + EscH(FTracks[I].Patch) + '</span>' +
        '</div>' +
        '<button type="button" class="inp-blame-chip' + IfThen(LEditsCount > 0, ' has-edits', '') +
          '" style="--blame-c:' + LLatestCol + '" data-blame-part="' + IntToStr(I) + '" title="Inspect Git-Blame history for ' +
          EscH(FTracks[I].Name) + '">' +
          IfThen(LEditsCount > 0, 'v' + IntToStr(LLatestRev) + ' · ' + IntToStr(LEditsCount), 'v0') +
        '</button>' +
      '</div>' +
      '<div class="inp-hdr-controls">' +
        '<button type="button" class="inp-ms-btn' + IfThen(FTracks[I].Muted, ' is-mute', '') + '" data-m="' + IntToStr(I) + '" title="Mute ' + EscH(FTracks[I].Name) + '">M</button>' +
        '<button type="button" class="inp-ms-btn' + IfThen(FTracks[I].Solo, ' is-solo', '') + '" data-s="' + IntToStr(I) + '" title="Solo ' + EscH(FTracks[I].Name) + '">S</button>' +
        '<input type="range" class="inp-vol-slider" min="0" max="125" value="' + IntToStr(Round(FTracks[I].Gain * 100.0)) +
          '" data-g="' + IntToStr(I) + '" aria-label="' + EscH(FTracks[I].Name) + ' gain">' +
        '<button type="button" class="inp-paint-btn' + IfThen(FTracks[I].TargetPaint, ' active', '') + '" data-p="' + IntToStr(I) +
          '" title="Toggle WFC Guided Inpaint target on ' + EscH(FTracks[I].Name) + '">' +
          IfThen(FTracks[I].TargetPaint, 'Paint ON', 'Lock') +
        '</button>' +
      '</div>';

    LBox.appendChild(LRow);

    // Wire per-track controls with captured loop index
    LBtnM := TJSHTMLElement(LRow.querySelector('[data-m]'));
    LBtnS := TJSHTMLElement(LRow.querySelector('[data-s]'));
    LBtnP := TJSHTMLElement(LRow.querySelector('[data-p]'));
    LBtnBlame := TJSHTMLElement(LRow.querySelector('[data-blame-part]'));
    LGainInp := TJSHTMLInputElement(LRow.querySelector('[data-g]'));

    asm
      (function(self, idx, bm, bs, bp, bb, gi) {
        if (bm) bm.addEventListener('click', function() {
          self.FTracks[idx].Muted = !self.FTracks[idx].Muted;
          self.UpdateAudioGains();
          self.RenderTrackHeaders();
          self.FNeedsRedraw = true;
        });
        if (bs) bs.addEventListener('click', function() {
          self.FTracks[idx].Solo = !self.FTracks[idx].Solo;
          self.UpdateAudioGains();
          self.RenderTrackHeaders();
          self.FNeedsRedraw = true;
        });
        if (bp) bp.addEventListener('click', function() {
          self.FTracks[idx].TargetPaint = !self.FTracks[idx].TargetPaint;
          self.RenderTrackHeaders();
          self.RenderSelectionSummary();
          self.SyncVoxelState();
          self.FNeedsRedraw = true;
        });
        if (gi) gi.addEventListener('input', function() {
          self.FTracks[idx].Gain = Math.max(0, Math.min(1.25, parseFloat(gi.value || '100') / 100.0));
          self.UpdateAudioGains();
        });
        if (bb) bb.addEventListener('click', function() {
          // Jump to first edited blame span on this track (or highlight in history)
          var spans = self.FTracks[idx].BlameSpans;
          for (var k = 0; k < spans.length; k++) {
            if (spans[k].RevIndex > 0) {
              self.FSelectedBlamePart = idx;
              self.FSelectedBlameSpanIdx = k;
              self.RenderBlameInspector();
              self.FNeedsRedraw = true;
              return;
            }
          }
          if (self.FOnToast) self.FOnToast(self.FTracks[idx].Name + ' is untouched Original (v0).', false);
        });
      })(this, I, LBtnM, LBtnS, LBtnP, LBtnBlame, LGainInp);
    end;
  end;
end;

procedure TStudioInpaintWorkbench.RenderMinimap;
var
  LCvs: TJSHTMLCanvasElement;
  LCtx: TJSCanvasRenderingContext2D;
  LW, LH, LX0, LX1, LPlayX: Double;
  P, S: Integer;
  LSpan: TBlameSpanRec;
begin
  LCvs := CvsEl('inpaint-minimap-canvas');
  LCtx := MakeCanvasHiDpi(LCvs, 34, LW, LH);
  if LCtx = nil then Exit;

  LCtx.fillStyle := '#070e18';
  LCtx.fillRect(0, 0, LW, LH);

  // Bar ticks
  LCtx.strokeStyle := 'rgba(148,163,184,0.16)';
  LCtx.lineWidth := 1.0;
  for P := 1 to FBarCount - 1 do
  begin
    LX0 := (BarStartSec(P) / Max(0.1, FDurationSec)) * LW;
    LCtx.beginPath;
    LCtx.moveTo(LX0, 0);
    LCtx.lineTo(LX0, LH);
    LCtx.stroke;
  end;

  // Mini blame stripes across all 6 tracks (shows where edits live across the whole song!)
  for P := 0 to 5 do
  begin
    for S := 0 to High(FTracks[P].BlameSpans) do
    begin
      LSpan := FTracks[P].BlameSpans[S];
      if LSpan.RevIndex <= 0 then Continue;
      LX0 := (LSpan.StartSec / Max(0.1, FDurationSec)) * LW;
      LX1 := (LSpan.EndSec / Max(0.1, FDurationSec)) * LW;
      LCtx.fillStyle := BlameColor(LSpan.ColorIndex);
      LCtx.fillRect(LX0, 4.0 + P * 4.2, Max(2.5, LX1 - LX0), 3.0);
    end;
  end;

  // Inpaint Selection window
  LX0 := (FSelStartSec / Max(0.1, FDurationSec)) * LW;
  LX1 := (FSelEndSec / Max(0.1, FDurationSec)) * LW;
  LCtx.fillStyle := 'rgba(34,211,238,0.22)';
  LCtx.fillRect(LX0, 0, Max(2.0, LX1 - LX0), LH);
  LCtx.strokeStyle := '#22d3ee';
  LCtx.lineWidth := 1.4;
  LCtx.strokeRect(LX0 + 0.5, 0.5, Max(1.0, LX1 - LX0 - 1.0), LH - 1.0);

  // Active Viewport Box
  LX0 := (FViewStartSec / Max(0.1, FDurationSec)) * LW;
  LX1 := (FViewEndSec / Max(0.1, FDurationSec)) * LW;
  LCtx.strokeStyle := 'rgba(248,250,252,0.75)';
  LCtx.lineWidth := 1.5;
  LCtx.strokeRect(LX0 + 0.5, 1.5, Max(8.0, LX1 - LX0 - 1.0), LH - 3.0);

  // Playhead needle
  LPlayX := (CurrentPlaySec / Max(0.1, FDurationSec)) * LW;
  LCtx.strokeStyle := '#f8fafc';
  LCtx.lineWidth := 1.8;
  LCtx.beginPath;
  LCtx.moveTo(LPlayX, 0);
  LCtx.lineTo(LPlayX, LH);
  LCtx.stroke;
end;

procedure TStudioInpaintWorkbench.RenderTracksCanvas;
var
  LCvs: TJSHTMLCanvasElement;
  LCtx: TJSCanvasRenderingContext2D;
  LW, LH, LX, LX0, LX1, LY, LMidY, LNoteY, LNoteH, LPlayX, LNormP: Double;
  I, J, P, S, LMinMidi, LMaxMidi, LMidi, LBin, LBinCount: Integer;
  LBars, LCells, LNotes, LDrums: TJSArray;
  LBarObj, LCellObj, LNoteObj, LDrumObj, LScore: TJSObject;
  LSpan: TBlameSpanRec;
  LChord, LArc, LCol, LTag: String;
  LAnySolo, LMuted: Boolean;
  LStartS, LDurS, LVel: Double;
  LMinPerRole, LMaxPerRole: array[0..2] of Integer;
begin
  LCvs := CvsEl('inpaint-tracks-canvas');
  LCtx := MakeCanvasHiDpi(LCvs, CRulerHeight + 6 * CLaneHeight, LW, LH);
  if LCtx = nil then Exit;

  LCtx.fillStyle := '#060c15';
  LCtx.fillRect(0, 0, LW, LH);

  LAnySolo := False;
  for P := 0 to 5 do if FTracks[P].Solo then LAnySolo := True;

  // 1. Lane Backgrounds & horizontal dividers
  LCtx.fillStyle := '#0b1525';
  LCtx.fillRect(0, 0, LW, CRulerHeight);
  for P := 0 to 5 do
  begin
    LY := CRulerHeight + P * CLaneHeight;
    LMuted := FTracks[P].Muted or (LAnySolo and (not FTracks[P].Solo));
    if (P mod 2) = 0 then LCtx.fillStyle := '#08101c'
    else LCtx.fillStyle := '#0a1322';
    LCtx.fillRect(0, LY, LW, CLaneHeight);
    if FTracks[P].TargetPaint then
    begin
      LCtx.fillStyle := HexAlpha(CPartColors[P], 0.045);
      LCtx.fillRect(0, LY, LW, CLaneHeight);
    end;
    if LMuted then
    begin
      LCtx.fillStyle := 'rgba(2,6,14,0.45)';
      LCtx.fillRect(0, LY, LW, CLaneHeight);
    end;
    LCtx.strokeStyle := 'rgba(148,163,184,0.12)';
    LCtx.lineWidth := 1.0;
    LCtx.beginPath;
    LCtx.moveTo(0, LY + 0.5);
    LCtx.lineTo(LW, LY + 0.5);
    LCtx.stroke;
  end;

  // 2. Bar Grid + Conductor Ruler (Bar Numbers, Chords, Arc)
  LBars := JArr(FData, 'bars');
  if LBars <> nil then
  begin
    LCtx.font := 'bold 10px ui-monospace, Consolas, monospace';
    LCtx.textBaseline := 'middle';
    for I := 0 to LBars.Length - 1 do
    begin
      LBarObj := TJSObject(LBars[I]);
      LX0 := SecToX(JNum(LBarObj, 'start_sec', 0.0), LW);
      LX1 := SecToX(JNum(LBarObj, 'end_sec', 0.0), LW);
      if (LX1 < 0) or (LX0 > LW) then Continue;

      // Vertical bar line
      LCtx.strokeStyle := 'rgba(148,163,184,0.22)';
      LCtx.lineWidth := 1.0;
      LCtx.beginPath;
      LCtx.moveTo(LX0 + 0.5, 0);
      LCtx.lineTo(LX0 + 0.5, LH);
      LCtx.stroke();

      // Beat subdivisions when zoomed in enough
      if (LX1 - LX0) > 64.0 then
      begin
        LCtx.strokeStyle := 'rgba(148,163,184,0.08)';
        for J := 1 to 3 do
        begin
          LX := LX0 + (LX1 - LX0) * (Double(J) / 4.0);
          LCtx.beginPath;
          LCtx.moveTo(LX + 0.5, CRulerHeight);
          LCtx.lineTo(LX + 0.5, LH);
          LCtx.stroke();
        end;
      end;

      // Bar label + chord pill in ruler
      if (LX1 - LX0) > 26.0 then
      begin
        LCtx.fillStyle := '#cbd5e1';
        LCtx.textAlign := 'left';
        LCtx.fillText('B' + IntToStr(I + 1), LX0 + 5.0, 11.0);
        LChord := JStr(LBarObj, 'chord', '');
        LArc := StringReplace(JStr(LBarObj, 'arc', ''), 'arc_', '', []);
        if (LChord <> '') and ((LX1 - LX0) > 48.0) then
        begin
          LCtx.fillStyle := '#22d3ee';
          LCtx.fillText(LChord, LX0 + 5.0, 25.0);
        end;
        if (LArc <> '') and ((LX1 - LX0) > 90.0) then
        begin
          LCtx.fillStyle := '#94a3b8';
          LCtx.fillText(LArc, LX0 + 38.0, 25.0);
        end;
      end;
    end;
  end;

  // 3. Translucent Stem Waveforms Backdrop (direct from Web Audio AudioBuffers!)
  for P := 0 to 5 do
  begin
    LBinCount := Length(FTracks[P].Peaks);
    if LBinCount = 0 then Continue;
    LY := CRulerHeight + P * CLaneHeight;
    LMidY := LY + CLaneHeight * 0.5;
    LMuted := FTracks[P].Muted or (LAnySolo and (not FTracks[P].Solo));
    LCtx.fillStyle := HexAlpha(CPartColors[P], IfThen(LMuted, 0.06, 0.16));
    for LBin := 0 to LBinCount - 1 do
    begin
      LStartS := (Double(LBin) / Double(LBinCount)) * FDurationSec;
      LDurS := FDurationSec / Double(LBinCount);
      LX0 := SecToX(LStartS, LW);
      LX1 := SecToX(LStartS + LDurS, LW);
      if (LX1 < 0) or (LX0 > LW) then Continue;
      LNoteH := FTracks[P].Peaks[LBin] * (CLaneHeight * 0.42);
      if LNoteH < 0.8 then Continue;
      LCtx.fillRect(LX0, LMidY - LNoteH, Max(1.2, LX1 - LX0), LNoteH * 2.0);
    end;
  end;

  // 4. Git-Blame Per-Track / Per-Segment Overlay Ribbons
  if FShowBlame then
  begin
    for P := 0 to 5 do
    begin
      LY := CRulerHeight + P * CLaneHeight;
      for S := 0 to High(FTracks[P].BlameSpans) do
      begin
        LSpan := FTracks[P].BlameSpans[S];
        if LSpan.RevIndex <= 0 then Continue;
        LX0 := Max(0.0, SecToX(LSpan.StartSec, LW));
        LX1 := Min(LW, SecToX(LSpan.EndSec, LW));
        if LX1 <= LX0 + 1.0 then Continue;
        LCol := BlameColor(LSpan.ColorIndex);

        // Subtle blame wash across edited region
        LCtx.fillStyle := HexAlpha(LCol, IfThen((FSelectedBlamePart = P) and (FSelectedBlameSpanIdx = S), 0.24, 0.12));
        LCtx.fillRect(LX0, LY + 1.0, LX1 - LX0, CLaneHeight - 2.0);

        // Crisp top Git-Blame commit ribbon
        LCtx.fillStyle := LCol;
        LCtx.fillRect(LX0, LY + 1.0, LX1 - LX0, 12.0);

        // Blame border
        LCtx.strokeStyle := HexAlpha(LCol, 0.72);
        LCtx.lineWidth := IfThen((FSelectedBlamePart = P) and (FSelectedBlameSpanIdx = S), 2.0, 1.0);
        LCtx.strokeRect(LX0 + 0.5, LY + 1.5, Max(1.0, LX1 - LX0 - 1.0), CLaneHeight - 3.0);

        if (LX1 - LX0) > 26.0 then
        begin
          LTag := 'v' + IntToStr(LSpan.RevIndex) + IfThen(LSpan.OpKind = 'revert', ' ↩', '') +
            IfThen((LX1 - LX0) > 96.0, ' · ' + Copy(LSpan.LabelText, 1, 18), '');
          LCtx.font := 'bold 9px ui-monospace, Consolas, monospace';
          LCtx.fillStyle := '#061018';
          LCtx.textAlign := 'left';
          LCtx.textBaseline := 'middle';
          LCtx.fillText(LTag, LX0 + 4.0, LY + 7.2);
        end;
      end;
    end;
  end;

  // 5. Piano-Roll Notes (Roles 0..2) & Drum Hit Diamonds (Drums 3..5)
  LScore := JObj(FData, 'score');
  LCells := JArr(LScore, 'cells');
  if LCells <> nil then
  begin
    // Auto-compute comfortable pitch bounds per melodic track
    for P := 0 to 2 do begin LMinPerRole[P] := 999; LMaxPerRole[P] := -1; end;
    for I := 0 to LCells.Length - 1 do
    begin
      LNotes := JArr(TJSObject(LCells[I]), 'notes');
      if LNotes = nil then Continue;
      for J := 0 to LNotes.Length - 1 do
      begin
        LNoteObj := TJSObject(LNotes[J]);
        P := Trunc(JNum(LNoteObj, 'role', 0));
        LMidi := Trunc(JNum(LNoteObj, 'midi', 60));
        if (P >= 0) and (P <= 2) then
        begin
          if LMidi < LMinPerRole[P] then LMinPerRole[P] := LMidi;
          if LMidi > LMaxPerRole[P] then LMaxPerRole[P] := LMidi;
        end;
      end;
    end;
    for P := 0 to 2 do
    begin
      if LMaxPerRole[P] < 0 then begin LMinPerRole[P] := 36 + P * 12; LMaxPerRole[P] := 60 + P * 12; end
      else
      begin
        LMinPerRole[P] := Max(12, LMinPerRole[P] - 3);
        LMaxPerRole[P] := Min(115, Max(LMinPerRole[P] + 12, LMaxPerRole[P] + 3));
      end;
    end;

    for I := 0 to LCells.Length - 1 do
    begin
      LCellObj := TJSObject(LCells[I]);
      LStartS := JNum(LCellObj, 'start_sec', 0.0);
      LDurS := JNum(LCellObj, 'dur_sec', 0.25);
      LX0 := SecToX(LStartS, LW);
      LX1 := SecToX(LStartS + LDurS, LW);
      if (LX1 < 0) or (LX0 > LW) then Continue;

      LNotes := JArr(LCellObj, 'notes');
      if LNotes <> nil then
      begin
        for J := 0 to LNotes.Length - 1 do
        begin
          LNoteObj := TJSObject(LNotes[J]);
          P := Trunc(JNum(LNoteObj, 'role', 0));
          if (P < 0) or (P > 2) then Continue;
          LMidi := Trunc(JNum(LNoteObj, 'midi', 60));
          LVel := Max(0.25, Min(1.0, JNum(LNoteObj, 'vel', 90) / 127.0));
          LMuted := FTracks[P].Muted or (LAnySolo and (not FTracks[P].Solo));
          LMinMidi := LMinPerRole[P];
          LMaxMidi := LMaxPerRole[P];
          LNormP := (Double(LMidi - LMinMidi) / Double(Max(1, LMaxMidi - LMinMidi)));
          LY := CRulerHeight + P * CLaneHeight;
          LNoteY := LY + 15.0 + (1.0 - LNormP) * (CLaneHeight - 23.0);
          LNoteH := IfThen(JBool(LNoteObj, 'attack', True), 6.5, 4.5);

          LCtx.fillStyle := HexAlpha(CPartColors[P],
            IfThen(LMuted, 0.22, IfThen(JBool(LNoteObj, 'attack', True), 0.55 + 0.45 * LVel, 0.42)));
          LCtx.fillRect(LX0 + 0.5, LNoteY - LNoteH * 0.5, Max(2.2, LX1 - LX0 - 1.0), LNoteH);
          if JBool(LNoteObj, 'attack', True) and (not LMuted) then
          begin
            LCtx.fillStyle := '#f8fafc';
            LCtx.fillRect(LX0 + 0.5, LNoteY - LNoteH * 0.5, Min(2.0, Max(1.2, (LX1 - LX0) * 0.25)), LNoteH);
          end;
        end;
      end;

      LDrums := JArr(LCellObj, 'drums');
      if LDrums <> nil then
      begin
        for J := 0 to LDrums.Length - 1 do
        begin
          LDrumObj := TJSObject(LDrums[J]);
          P := 3 + Trunc(JNum(LDrumObj, 'drum', 0));
          if (P < 3) or (P > 5) then Continue;
          LVel := Max(0.3, Min(1.0, JNum(LDrumObj, 'vel', 100) / 127.0));
          LMuted := FTracks[P].Muted or (LAnySolo and (not FTracks[P].Solo));
          LY := CRulerHeight + P * CLaneHeight;
          LMidY := LY + CLaneHeight * 0.56;
          LNoteH := 6.0 + LVel * 14.0;
          LCtx.fillStyle := HexAlpha(CPartColors[P], IfThen(LMuted, 0.2, 0.92));
          // Crisp percussion transient diamond + bar
          LCtx.beginPath;
          LCtx.moveTo(LX0 + 4.0, LMidY - LNoteH * 0.5);
          LCtx.lineTo(LX0 + 8.5, LMidY);
          LCtx.lineTo(LX0 + 4.0, LMidY + LNoteH * 0.5);
          LCtx.lineTo(LX0 - 0.5, LMidY);
          LCtx.closePath;
          LCtx.fill;
        end;
      end;
    end;
  end;

  // 5B. Optional Split Vocal Track Melody & Syllable Overlay Ribbon (when vocal_score is present)
  if (FData <> nil) and isObject(FData['vocal_score']) and
     isArray(TJSObject(FData['vocal_score'])['events']) then
  begin
    LNotes := JArr(TJSObject(FData['vocal_score']), 'events');
    if (LNotes <> nil) and (LNotes.Length > 0) then
    begin
      LNormP := Max(8000.0, JNum(TJSObject(FData['vocal_score']), 'sample_rate', 48000.0));
      LY := CRulerHeight + 2 * CLaneHeight; { Overlay cleanly along top band of Lead lane }
      for J := 0 to LNotes.Length - 1 do
      begin
        LNoteObj := TJSObject(LNotes[J]);
        LStartS := JNum(LNoteObj, 'start_frame', 0.0) / LNormP;
        LDurS := Max(0.05, JNum(LNoteObj, 'duration_frames', 6000.0) / LNormP);
        LX0 := SecToX(LStartS, LW);
        LX1 := SecToX(LStartS + LDurS, LW);
        if (LX1 < 0) or (LX0 > LW) then Continue;
        LMidi := Trunc(JNum(LNoteObj, 'midi', 64));
        LNoteY := LY + 6.0 + (1.0 - Max(0.0, Min(1.0, (LMidi - 50.0) / 28.0))) * 14.0;
        LCtx.fillStyle := 'rgba(244,114,182,0.88)';
        LCtx.fillRect(LX0 + 0.5, LNoteY - 2.5, Max(3.0, LX1 - LX0 - 1.0), 5.0);
        if Trunc(JNum(LNoteObj, 'stress', 0)) >= 2 then
        begin
          LCtx.fillStyle := '#fde047';
          LCtx.fillRect(LX0 + 0.5, LNoteY - 3.5, 2.5, 7.0);
        end;
      end;
    end;
  end;

  // 6. Active Guided Inpaint Selection Overlay & Target Zone Glow
  LX0 := SecToX(FSelStartSec, LW);
  LX1 := SecToX(FSelEndSec, LW);
  if LX1 > LX0 then
  begin
    // Ruler selection cap
    LCtx.fillStyle := 'rgba(34,211,238,0.28)';
    LCtx.fillRect(LX0, 0, LX1 - LX0, CRulerHeight);

    // Highlight ONLY the armed TargetPaint lanes strongly, subtle frame on locked lanes
    for P := 0 to 5 do
    begin
      LY := CRulerHeight + P * CLaneHeight;
      if FTracks[P].TargetPaint then
      begin
        LCtx.fillStyle := 'rgba(34,211,238,0.14)';
        LCtx.fillRect(LX0, LY, LX1 - LX0, CLaneHeight);
        LCtx.save;
        LCtx.strokeStyle := '#22d3ee';
        LCtx.lineWidth := 1.6;
        LCtx.setLineDash(TJSArray.new(5, 3));
        LCtx.strokeRect(LX0 + 1.0, LY + 1.0, Max(1.0, LX1 - LX0 - 2.0), CLaneHeight - 2.0);
        LCtx.restore;
      end
      else
      begin
        LCtx.fillStyle := 'rgba(148,163,184,0.03)';
        LCtx.fillRect(LX0, LY, LX1 - LX0, CLaneHeight);
      end;
    end;

    // Left & Right tactile selection rails + triangular handles in ruler
    LCtx.strokeStyle := '#22d3ee';
    LCtx.lineWidth := 2.0;
    LCtx.beginPath;
    LCtx.moveTo(LX0, 0); LCtx.lineTo(LX0, LH);
    LCtx.moveTo(LX1, 0); LCtx.lineTo(LX1, LH);
    LCtx.stroke;

    LCtx.fillStyle := '#22d3ee';
    // Left grip tab
    LCtx.fillRect(LX0 - 2.0, 2.0, 10.0, 14.0);
    // Right grip tab
    LCtx.fillRect(LX1 - 8.0, 2.0, 10.0, 14.0);
  end;

  // 7. Live Playhead Laser Curtain
  LPlayX := SecToX(CurrentPlaySec, LW);
  if (LPlayX >= -2.0) and (LPlayX <= LW + 2.0) then
  begin
    LCtx.strokeStyle := '#f8fafc';
    LCtx.lineWidth := 2.0;
    LCtx.beginPath;
    LCtx.moveTo(LPlayX, 0);
    LCtx.lineTo(LPlayX, LH);
    LCtx.stroke();
    LCtx.fillStyle := '#f8fafc';
    LCtx.beginPath;
    LCtx.moveTo(LPlayX - 6.0, 0);
    LCtx.lineTo(LPlayX + 6.0, 0);
    LCtx.lineTo(LPlayX, 8.0);
    LCtx.closePath;
    LCtx.fill;
  end;
end;

procedure TStudioInpaintWorkbench.RenderSelectionSummary;
var
  LB0, LB1, LC0, LC1, I, LTargetCount, LDepth, LMaxDepth: Integer;
  LTargets: String;
  LRunBtn: TJSHTMLElement;
begin
  LB0 := SecToBarIndex(FSelStartSec + 0.005);
  LB1 := SecToBarIndex(Max(FSelStartSec + 0.01, FSelEndSec - 0.005));
  LC0 := SecToCellIndex(FSelStartSec + 0.005);
  LC1 := SecToCellIndex(Max(FSelStartSec + 0.01, FSelEndSec - 0.005));

  LTargets := '';
  LTargetCount := 0;
  for I := 0 to 5 do
    if FTracks[I].TargetPaint then
    begin
      Inc(LTargetCount);
      if LTargets <> '' then LTargets := LTargets + ' + ';
      LTargets := LTargets + CPartLabels[I];
    end;
  if LTargets = '' then LTargets := 'None (click Paint on 1+ tracks)';

  if El('inp-sel-badge') <> nil then
    El('inp-sel-badge').textContent := 'Bars ' + IntToStr(LB0 + 1) + '–' + IntToStr(LB1 + 1) +
      ' (' + FmtSecMs(FSelStartSec) + ' → ' + FmtSecMs(FSelEndSec) + ') · ' +
      IntToStr(Max(1, LC1 - LC0 + 1)) + ' cells';

  if El('inp-targets-readout') <> nil then
    El('inp-targets-readout').textContent := LTargets;

  LDepth := Trunc(JNum(FData, 'inpaint_depth', 0));
  LMaxDepth := Trunc(JNum(FData, 'max_inpaint_depth', 24));
  LRunBtn := El('btn-inp-run');
  if LRunBtn <> nil then
  begin
    if LDepth >= LMaxDepth then
      LRunBtn.textContent := 'Max Version Depth (' + IntToStr(LMaxDepth) + ') Reached'
    else
      LRunBtn.innerHTML := '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-spark"/></svg> ' +
        'Re-Imagine Selection (Create v' + IntToStr(Trunc(JNum(FData, 'current_rev_index', 0)) + 1) + ')';
  end;
end;

procedure TStudioInpaintWorkbench.RenderBlameInspector;
var
  LBar: TJSHTMLElement;
  LSpan: TBlameSpanRec;
  LCol: String;
  LBtnSel, LBtnPrev, LBtnRevPart, LBtnClose: TJSHTMLElement;
begin
  LBar := El('inp-blame-inspector');
  if LBar = nil then Exit;
  if (FSelectedBlamePart < 0) or (FSelectedBlamePart > 5) or
     (FSelectedBlameSpanIdx < 0) or (FSelectedBlameSpanIdx > High(FTracks[FSelectedBlamePart].BlameSpans)) then
  begin
    LBar.setAttribute('hidden', 'hidden');
    Exit;
  end;

  LSpan := FTracks[FSelectedBlamePart].BlameSpans[FSelectedBlameSpanIdx];
  LCol := BlameColor(LSpan.ColorIndex);
  LBar.removeAttribute('hidden');
  LBar.style.setProperty('--blame-c', LCol);
  LBar.innerHTML :=
    '<div class="inp-bi-copy">' +
      '<span class="inp-bi-tag" style="background:' + LCol + '">v' + IntToStr(LSpan.RevIndex) + '</span>' +
      '<strong>' + EscH(CPartLabels[FSelectedBlamePart]) + ' · Bars ' +
        IntToStr(LSpan.StartBar + 1) + '–' + IntToStr(LSpan.EndBar + 1) + '</strong>' +
      '<span class="muted">' + EscH(LSpan.LabelText) +
        IfThen(LSpan.Seed > 0, ' · seed ' + IntToStr(LSpan.Seed), '') + '</span>' +
    '</div>' +
    '<div class="inp-bi-actions">' +
      '<button type="button" id="btn-bi-select" class="btn btn-sm">Select Range</button>' +
      IfThen((LSpan.ParentJobId <> ''),
        '<button type="button" id="btn-bi-open-parent" class="btn btn-sm">Audition Before</button>', '') +
      IfThen(LSpan.CanRevert,
        '<button type="button" id="btn-bi-revert-part" class="btn btn-danger btn-sm">↩ Revert ' +
          EscH(CPartLabels[FSelectedBlamePart]) + ' Only</button>', '') +
      '<button type="button" id="btn-bi-close" class="btn btn-sm" aria-label="Close">×</button>' +
    '</div>';

  LBtnSel := El('btn-bi-select');
  LBtnPrev := El('btn-bi-open-parent');
  LBtnRevPart := El('btn-bi-revert-part');
  LBtnClose := El('btn-bi-close');

  if LBtnRevPart <> nil then
    LBtnRevPart.onclick := function(AE: TJSMouseEvent): Boolean
    var
      LFlags: array[0..5] of Boolean;
      K: Integer;
    begin
      for K := 0 to 5 do LFlags[K] := (K = FSelectedBlamePart);
      SubmitSurgicalRevert(LSpan.ParentJobId, LSpan.JobId, 'edit_part',
        'Revert v' + IntToStr(LSpan.RevIndex) + ' on ' + CPartLabels[FSelectedBlamePart],
        LSpan.StartFrame, LSpan.EndFrame, LSpan.StartBar, LSpan.EndBar, LFlags);
      Result := True;
    end;

  asm
    var self = this;
    var sp = LSpan;
    if (LBtnSel) LBtnSel.addEventListener('click', function() {
      self.FSelStartSec = sp.StartSec;
      self.FSelEndSec = sp.EndSec;
      self.FitSelection();
      self.RenderSelectionSummary();
      self.SyncVoxelState();
    });
    if (LBtnPrev) LBtnPrev.addEventListener('click', function() {
      if (self.FOnSwitchJob) self.FOnSwitchJob(sp.ParentJobId);
      else self.OpenJob(sp.ParentJobId, true);
    });
    if (LBtnClose) LBtnClose.addEventListener('click', function() {
      self.FSelectedBlamePart = -1;
      self.FSelectedBlameSpanIdx = -1;
      self.RenderBlameInspector();
      self.FNeedsRedraw = true;
    });
  end;
end;

procedure TStudioInpaintWorkbench.RenderHistoryTree;
var
  LBox, LDepthBadge, LBtnV0: TJSHTMLElement;
  LCommits, LBranches, LTouched: TJSArray;
  LC, LB: TJSObject;
  I, P, LRevIdx, LDepth, LMaxDepth, LSb, LEb: Integer;
  LJobId, LParentId, LOpKind, LLabel, LGuide, LShort, LCol, LHtml, LChipsHtml, LTimeTxt: String;
  LIsHead, LCanRev: Boolean;
  LSf, LEf, LChanged: Double;
begin
  LBox := El('inp-history-list');
  if LBox = nil then Exit;

  LDepth := Trunc(JNum(FData, 'inpaint_depth', 0));
  LMaxDepth := Trunc(JNum(FData, 'max_inpaint_depth', 24));
  LDepthBadge := El('inp-depth-badge');
  if LDepthBadge <> nil then
    LDepthBadge.textContent := 'Depth ' + IntToStr(LDepth) + ' / ' + IntToStr(LMaxDepth);

  LBtnV0 := El('btn-inp-compare-v0');
  if LBtnV0 <> nil then
  begin
    if (JStr(FData, 'root_job_id', '') <> '') and (JStr(FData, 'root_job_id', '') <> FJobId) then
      LBtnV0.removeAttribute('hidden')
    else
      LBtnV0.setAttribute('hidden', 'hidden');
  end;

  LCommits := JArr(FData, 'commits');
  if (LCommits = nil) or (LCommits.Length = 0) then
  begin
    LBox.innerHTML := '<p class="muted">No revisions loaded yet.</p>';
    Exit;
  end;

  LHtml := '';
  // Display newest commit first (git log order!)
  for I := LCommits.Length - 1 downto 0 do
  begin
    LC := TJSObject(LCommits[I]);
    LRevIdx := Trunc(JNum(LC, 'rev_index', I));
    LJobId := JStr(LC, 'job_id', '');
    LParentId := JStr(LC, 'parent_job_id', '');
    LOpKind := JStr(LC, 'op_kind', 'inpaint');
    LLabel := JStr(LC, 'label', 'Revision');
    LGuide := JStr(LC, 'guidance_summary', '');
    LShort := JStr(LC, 'short_hash', '');
    LIsHead := JBool(LC, 'is_head', False);
    LCanRev := JBool(LC, 'can_revert', False);
    LSb := Trunc(JNum(LC, 'start_bar', 0));
    LEb := Trunc(JNum(LC, 'end_bar', 0));
    LSf := JNum(LC, 'start_frame', 0);
    LEf := JNum(LC, 'end_frame', FMusicFrames);
    LChanged := JNum(LC, 'changed_cells', 0);
    LCol := BlameColor(Trunc(JNum(LC, 'color_index', 0)));
    LTimeTxt := JStr(LC, 'created_at_iso', '');
    if Length(LTimeTxt) >= 19 then LTimeTxt := Copy(LTimeTxt, 12, 8);

    // Per-part chips with surgical 1-track revert buttons!
    LChipsHtml := '';
    LTouched := JArr(LC, 'parts_touched');
    if (LTouched <> nil) and (LRevIdx > 0) and (LOpKind <> 'reperform') then
    begin
      for P := 0 to Min(5, LTouched.Length - 1) do
        if Boolean(LTouched[P]) then
        begin
          LChipsHtml := LChipsHtml +
            '<span class="inp-part-rev-chip" style="--part-c:' + CPartColors[P] + '">' +
              '<span>' + EscH(CPartLabels[P]) + '</span>' +
              IfThen(LCanRev,
                '<button type="button" class="inp-part-undo-btn" data-rev-idx="' + IntToStr(I) +
                '" data-rev-part="' + IntToStr(P) + '" title="Revert ONLY ' + EscH(CPartLabels[P]) +
                ' from v' + IntToStr(LRevIdx) + ' (keeps all other tracks &amp; edits!)">↩</button>', '') +
            '</span>';
        end;
    end;

    LHtml := LHtml +
      '<div class="inp-commit-card' + IfThen(LIsHead, ' is-head', '') + '" style="--blame-c:' + LCol + '">' +
        '<div class="inp-commit-rail"><span class="inp-commit-dot" style="background:' + LCol + '"></span></div>' +
        '<div class="inp-commit-body">' +
          '<div class="inp-commit-head">' +
            '<div class="inp-commit-title-row">' +
              '<span class="inp-rev-pill" style="background:' + LCol + '">v' + IntToStr(LRevIdx) + '</span>' +
              '<code class="inp-rev-hash">' + EscH(LShort) + '</code>' +
              IfThen(LIsHead, '<span class="inp-head-pill">HEAD</span>', '') +
              '<span class="inp-op-pill op-' + EscH(LOpKind) + '">' + EscH(LOpKind) + '</span>' +
            '</div>' +
            '<span class="inp-commit-time">' + EscH(LTimeTxt) + '</span>' +
          '</div>' +
          '<div class="inp-commit-label">' + EscH(LLabel) + '</div>' +
          IfThen((LRevIdx > 0) and (LOpKind <> 'reperform'),
            '<div class="inp-commit-meta">Bars ' + IntToStr(LSb + 1) + '–' + IntToStr(LEb + 1) +
              IfThen(LChanged > 0, ' · ' + IntToStr(Trunc(LChanged)) + ' cells', '') +
              IfThen(JNum(LC, 'seed', 0) > 0, ' · seed ' + IntToStr(Trunc(JNum(LC, 'seed', 0))), '') +
              IfThen(LGuide <> '', ' · ' + EscH(LGuide), '') + '</div>', '') +
          IfThen(LChipsHtml <> '', '<div class="inp-commit-parts">' + LChipsHtml + '</div>', '') +
          '<div class="inp-commit-actions">' +
            IfThen(not LIsHead,
              '<button type="button" class="mini-btn" data-open-job="' + EscH(LJobId) + '">Inspect / Audition</button>', '') +
            IfThen((LRevIdx > 0) and (LEf > LSf),
              '<button type="button" class="mini-btn" data-sel-rev="' + IntToStr(I) + '">Highlight Bars</button>', '') +
            IfThen(LCanRev,
              '<button type="button" class="mini-btn mini-btn-warn" data-revert-all="' + IntToStr(I) +
              '" title="Undo all tracks from v' + IntToStr(LRevIdx) + ' onto current HEAD (non-destructive)">↩ Revert v' +
              IntToStr(LRevIdx) + '</button>', '') +
            IfThen(not LIsHead,
              '<button type="button" class="mini-btn" data-restore-snap="' + IntToStr(I) +
              '" title="Restore entire song to v' + IntToStr(LRevIdx) + ' as a new revision">Restore Full v' +
              IntToStr(LRevIdx) + '</button>', '') +
          '</div>' +
        '</div>' +
      '</div>';
  end;

  // Sibling branches off the same track lineage
  LBranches := JArr(FData, 'branches');
  if (LBranches <> nil) and (LBranches.Length > 0) then
  begin
    LHtml := LHtml + '<div class="inp-branches-box"><div class="inp-branches-title">Other Branches / Takes (' +
      IntToStr(LBranches.Length) + ')</div><div class="inp-branches-chips">';
    for I := 0 to Min(11, LBranches.Length - 1) do
    begin
      LB := TJSObject(LBranches[I]);
      LHtml := LHtml +
        '<button type="button" class="inp-branch-btn" data-open-job="' + EscH(JStr(LB, 'job_id', '')) + '">' +
          EscH(JStr(LB, 'label', JStr(LB, 'job_id', ''))) +
        '</button>';
    end;
    LHtml := LHtml + '</div></div>';
  end;

  LBox.innerHTML := LHtml;

  // Bind all commit & per-part revert buttons cleanly
  asm
    var self = this;
    var commits = LCommits;
    LBox.querySelectorAll('[data-open-job]').forEach(function(btn) {
      btn.addEventListener('click', function() {
        var jid = btn.getAttribute('data-open-job');
        if (!jid) return;
        if (self.FOnSwitchJob) self.FOnSwitchJob(jid);
        else self.OpenJob(jid, true);
      });
    });
    LBox.querySelectorAll('[data-sel-rev]').forEach(function(btn) {
      btn.addEventListener('click', function() {
        var idx = parseInt(btn.getAttribute('data-sel-rev'), 10);
        var c = commits[idx];
        if (!c) return;
        self.FSelStartSec = Math.max(0, (c.start_frame || 0) / Math.max(1, self.FSampleRate));
        self.FSelEndSec = Math.min(self.FDurationSec, (c.end_frame || self.FMusicFrames) / Math.max(1, self.FSampleRate));
        if (self.FSelEndSec <= self.FSelStartSec + 0.05) {
          self.FSelStartSec = self.BarStartSec(c.start_bar || 0);
          self.FSelEndSec = self.BarEndSec(c.end_bar || 0);
        }
        self.FitSelection();
        self.RenderSelectionSummary();
        self.SyncVoxelState();
        if (self.FVoxel) self.FVoxel.FocusCell(self.SecToCellIndex(self.FSelStartSec));
      });
    });
    LBox.querySelectorAll('[data-rev-part]').forEach(function(btn) {
      btn.addEventListener('click', function() {
        var idx = parseInt(btn.getAttribute('data-rev-idx'), 10);
        var pIdx = parseInt(btn.getAttribute('data-rev-part'), 10);
        var c = commits[idx];
        if (!c || !c.parent_job_id) return;
        var flags = [false, false, false, false, false, false];
        flags[pIdx] = true;
        var sf = (c.end_frame > c.start_frame) ? c.start_frame : 0;
        var ef = (c.end_frame > c.start_frame) ? c.end_frame : self.FMusicFrames;
        self.SubmitSurgicalRevert(
          c.parent_job_id, c.job_id, 'edit_part',
          'Revert v' + c.rev_index + ' on ' + (self.FTracks[pIdx] ? self.FTracks[pIdx].Name : ('Part ' + pIdx)),
          sf, ef, c.start_bar || 0, c.end_bar || 0, flags);
      });
    });
    LBox.querySelectorAll('[data-revert-all]').forEach(function(btn) {
      btn.addEventListener('click', function() {
        var idx = parseInt(btn.getAttribute('data-revert-all'), 10);
        var c = commits[idx];
        if (!c || !c.parent_job_id) return;
        var flags = [false, false, false, false, false, false];
        var any = false;
        if (Array.isArray(c.parts_touched)) {
          for (var p = 0; p < 6; p++) { flags[p] = !!c.parts_touched[p]; if (flags[p]) any = true; }
        }
        if (!any) flags = [true, true, true, true, true, true];
        var sf = (c.end_frame > c.start_frame) ? c.start_frame : 0;
        var ef = (c.end_frame > c.start_frame) ? c.end_frame : self.FMusicFrames;
        self.SubmitSurgicalRevert(
          c.parent_job_id, c.job_id, 'edit_all',
          'Revert v' + c.rev_index + ' (' + (c.label || 'edit') + ')',
          sf, ef, c.start_bar || 0, c.end_bar || 0, flags);
      });
    });
    LBox.querySelectorAll('[data-restore-snap]').forEach(function(btn) {
      btn.addEventListener('click', function() {
        var idx = parseInt(btn.getAttribute('data-restore-snap'), 10);
        var c = commits[idx];
        if (!c) return;
        var flags = [true, true, true, true, true, true];
        self.SubmitSurgicalRevert(
          c.job_id, '', 'full_snapshot',
          'Restore Full Snapshot v' + c.rev_index,
          0, self.FMusicFrames, 0, Math.max(0, self.FBarCount - 1), flags);
      });
    });
  end;
end;

procedure TStudioInpaintWorkbench.RenderAll;
begin
  RenderTrackHeaders;
  RenderSelectionSummary;
  RenderBlameInspector;
  RenderHistoryTree;
  UpdateTransportHud;
  UpdateVoxelHudButtons;
  RenderMinimap;
  RenderTracksCanvas;
end;

procedure TStudioInpaintWorkbench.HandleTracksPointerDown(AE: TJSEvent);
var
  LCvs: TJSHTMLCanvasElement;
  LRect: TJSDOMRect;
  LX, LY, LSec, LHandleLX, LHandleRX: Double;
  LP, S: Integer;
  LHitSpan: Boolean;
begin
  LCvs := CvsEl('inpaint-tracks-canvas');
  if (LCvs = nil) or (FData = nil) then Exit;
  LRect := LCvs.getBoundingClientRect;
  LX := 0.0; LY := 0.0;
  asm
    LX = (AE.clientX || 0) - LRect.left;
    LY = (AE.clientY || 0) - LRect.top;
    try { LCvs.setPointerCapture(AE.pointerId); } catch (e) {}
  end;
  LSec := XToSec(LX, LRect.width);
  LHandleLX := SecToX(FSelStartSec, LRect.width);
  LHandleRX := SecToX(FSelEndSec, LRect.width);

  // Check selection left/right handle grab (12 px tolerance)
  if Abs(LX - LHandleLX) <= 12.0 then
  begin
    FDragKind := dkHandleL;
    Exit;
  end;
  if Abs(LX - LHandleRX) <= 12.0 then
  begin
    FDragKind := dkHandleR;
    Exit;
  end;

  // Click in Conductor Ruler -> scrub playhead (or drag to select!)
  if LY <= CRulerHeight then
  begin
    FDragKind := dkScrub;
    SeekToSec(LSec, FIsPlaying);
    Exit;
  end;

  // Check click directly on a Git-Blame ribbon (top 14px of a lane) -> inspect blamed segment!
  LP := Trunc((LY - CRulerHeight) / CLaneHeight);
  if (LP >= 0) and (LP <= 5) and FShowBlame and (((LY - CRulerHeight) - LP * CLaneHeight) <= 16.0) then
  begin
    LHitSpan := False;
    for S := 0 to High(FTracks[LP].BlameSpans) do
      if (FTracks[LP].BlameSpans[S].RevIndex > 0) and
         (LSec >= FTracks[LP].BlameSpans[S].StartSec) and
         (LSec <= FTracks[LP].BlameSpans[S].EndSec) then
      begin
        FSelectedBlamePart := LP;
        FSelectedBlameSpanIdx := S;
        RenderBlameInspector;
        FNeedsRedraw := True;
        LHitSpan := True;
        Break;
      end;
    if LHitSpan then Exit;
  end;

  // Drag on multi-track lanes -> paint a new snapped inpaint selection range!
  FDragKind := dkSelect;
  FDragAnchorSec := SnapSec(LSec, False);
  FSelStartSec := FDragAnchorSec;
  FSelEndSec := SnapSec(LSec + 0.05, True);
  if FSelEndSec <= FSelStartSec + 0.05 then
    FSelEndSec := Min(FDurationSec, FSelStartSec + FDurationSec / Double(Max(1, FBarCount)));
  RenderSelectionSummary;
  SyncVoxelState;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.HandleTracksPointerMove(AE: TJSEvent);
var
  LCvs: TJSHTMLCanvasElement;
  LRect: TJSDOMRect;
  LX, LY, LSec, LHandleLX, LHandleRX, LA, LB: Double;
begin
  LCvs := CvsEl('inpaint-tracks-canvas');
  if (LCvs = nil) or (FData = nil) then Exit;
  LRect := LCvs.getBoundingClientRect;
  LX := 0.0; LY := 0.0;
  asm
    LX = (AE.clientX || 0) - LRect.left;
    LY = (AE.clientY || 0) - LRect.top;
  end;
  LSec := XToSec(LX, LRect.width);

  if FDragKind = dkNone then
  begin
    LHandleLX := SecToX(FSelStartSec, LRect.width);
    LHandleRX := SecToX(FSelEndSec, LRect.width);
    if (Abs(LX - LHandleLX) <= 10.0) or (Abs(LX - LHandleRX) <= 10.0) then
      LCvs.style.setProperty('cursor', 'ew-resize')
    else if LY <= CRulerHeight then
      LCvs.style.setProperty('cursor', 'pointer')
    else
      LCvs.style.setProperty('cursor', 'crosshair');
    Exit;
  end;

  if FDragKind = dkScrub then
  begin
    SeekToSec(LSec, FIsPlaying);
  end
  else if FDragKind = dkHandleL then
  begin
    LA := SnapSec(LSec, False);
    if LA < FSelEndSec - 0.1 then
    begin
      FSelStartSec := Max(0.0, LA);
      RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
    end;
  end
  else if FDragKind = dkHandleR then
  begin
    LB := SnapSec(LSec, True);
    if LB > FSelStartSec + 0.1 then
    begin
      FSelEndSec := Min(FDurationSec, LB);
      RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
    end;
  end
  else if FDragKind = dkSelect then
  begin
    if LSec >= FDragAnchorSec then
    begin
      FSelStartSec := FDragAnchorSec;
      FSelEndSec := Max(FDragAnchorSec + 0.2, SnapSec(LSec, True));
    end
    else
    begin
      FSelStartSec := SnapSec(LSec, False);
      FSelEndSec := Max(FSelStartSec + 0.2, SnapSec(FDragAnchorSec, True));
    end;
    FSelStartSec := Max(0.0, Min(FDurationSec - 0.1, FSelStartSec));
    FSelEndSec := Max(FSelStartSec + 0.1, Min(FDurationSec, FSelEndSec));
    RenderSelectionSummary; SyncVoxelState; FNeedsRedraw := True;
  end;
end;

procedure TStudioInpaintWorkbench.HandleTracksPointerUp(AE: TJSEvent);
begin
  FDragKind := dkNone;
end;

procedure TStudioInpaintWorkbench.HandleTracksWheel(AE: TJSEvent);
var
  LCvs: TJSHTMLCanvasElement;
  LRect: TJSDOMRect;
  LDx, LDy, LX, LAnchor, LSpan, LShift: Double;
  LCtrl, LShiftKey: Boolean;
begin
  LCvs := CvsEl('inpaint-tracks-canvas');
  if (LCvs = nil) or (FData = nil) then Exit;
  LRect := LCvs.getBoundingClientRect;
  LDx := 0.0; LDy := 0.0; LX := 0.0; LCtrl := False; LShiftKey := False;
  asm
    LDx = AE.deltaX || 0;
    LDy = AE.deltaY || 0;
    LX = (AE.clientX || 0) - LRect.left;
    LCtrl = !!(AE.ctrlKey || AE.metaKey);
    LShiftKey = !!AE.shiftKey;
  end;
  if LCtrl or (Abs(LDx) < Abs(LDy) * 0.5) and (not LShiftKey) then
  begin
    // Ctrl+Wheel (or vertical wheel when zoomed) -> smooth zoom around cursor!
    if LCtrl or ((FViewEndSec - FViewStartSec) < FDurationSec - 0.1) then
    begin
      AE.preventDefault;
      LAnchor := XToSec(LX, LRect.width);
      ZoomAround(IfThen(LDy > 0, 1.22, 0.82), LAnchor);
    end;
  end
  else
  begin
    // Horizontal scroll / Shift+Wheel -> smooth timeline pan!
    LSpan := FViewEndSec - FViewStartSec;
    if LSpan < FDurationSec - 0.05 then
    begin
      AE.preventDefault;
      LShift := (IfThen(Abs(LDx) > 0.1, LDx, LDy) / 400.0) * LSpan;
      FViewStartSec := Max(0.0, Min(FDurationSec - LSpan, FViewStartSec + LShift));
      FViewEndSec := FViewStartSec + LSpan;
      FNeedsRedraw := True;
    end;
  end;
end;

procedure TStudioInpaintWorkbench.HandleMinimapPointer(AE: TJSEvent);
var
  LMm: TJSHTMLCanvasElement;
  LRect: TJSDOMRect;
  LX, LTargetSec, LSpan, LNewS: Double;
  LEType: String;
  LButtons: Integer;
begin
  LMm := CvsEl('inpaint-minimap-canvas');
  if (LMm = nil) or (FData = nil) then Exit;
  LRect := LMm.getBoundingClientRect;
  LEType := ''; LX := 0.0; LButtons := 0;
  asm
    LEType = AE.type || '';
    LX = (AE.clientX || 0) - LRect.left;
    LButtons = AE.buttons || 0;
  end;
  if LEType = 'pointerdown' then
    FDragKind := dkMinimapPan
  else if (FDragKind <> dkMinimapPan) or (LButtons = 0) then
    Exit;

  LTargetSec := Max(0.0, Min(FDurationSec, (LX / Max(1.0, LRect.width)) * FDurationSec));
  LSpan := FViewEndSec - FViewStartSec;
  if LSpan < FDurationSec - 0.05 then
  begin
    LNewS := Max(0.0, Min(FDurationSec - LSpan, LTargetSec - LSpan * 0.5));
    FViewStartSec := LNewS;
    FViewEndSec := LNewS + LSpan;
    FNeedsRedraw := True;
  end
  else
    SeekToSec(LTargetSec, FIsPlaying);
end;

procedure TStudioInpaintWorkbench.SetPanelStatus(const AMsg: String; const AIsError, ABusy: Boolean);
var
  LEl: TJSHTMLElement;
begin
  LEl := El('inp-panel-status');
  if LEl = nil then Exit;
  if AMsg = '' then
  begin
    LEl.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LEl.removeAttribute('hidden');
  SetCls(LEl, 'is-error', AIsError);
  SetCls(LEl, 'is-busy', ABusy);
  LEl.textContent := AMsg;
end;

procedure TStudioInpaintWorkbench.SubmitGuidedInpaint;
var
  LParts, LCtrlParts: TJSArray;
  LCtrl, LPartRow, LEdit, LMeta, LWrite, LRespObj: TJSObject;
  LResp: TJSResponse;
  I, LActBias, LTonicBias, LMinP, LMaxP, LSeed, LB0, LB1: Integer;
  LHarm, LRhy, LAnyPart: Boolean;
  LStartF, LEndF: Double;
  LLabel, LGuide, LEng, LJobId, LPlanSha, LProjId, LSnapSha: String;
begin
  if FSubmitting or (FData = nil) then Exit;
  LPlanSha := JStr(FData, 'plan_sha256', '');
  if LPlanSha = '' then
  begin
    SetPanelStatus('This track has no retained WFC plan for Guided Inpainting.', True);
    Exit;
  end;

  LAnyPart := False;
  for I := 0 to 5 do if FTracks[I].TargetPaint then LAnyPart := True;
  LHarm := (InpEl('inp-harmony') <> nil) and InpEl('inp-harmony').checked;
  LRhy := (InpEl('inp-rhythm') <> nil) and InpEl('inp-rhythm').checked;
  if not (LAnyPart or LHarm or LRhy) then
  begin
    SetPanelStatus('Arm at least one track (Paint ON), Harmony, or Rhythm before re-imagining.', True);
    Exit;
  end;

  LActBias := StrToIntDef(IfThen(InpEl('inp-activity') <> nil, InpEl('inp-activity').value, '0'), 0);
  LTonicBias := StrToIntDef(IfThen(InpEl('inp-tonic-bias') <> nil, InpEl('inp-tonic-bias').value, '0'), 0);
  if LActBias <> 0 then LRhy := True;
  if LTonicBias <> 0 then LHarm := True;

  LMinP := Max(0, Min(127, StrToIntDef(IfThen(InpEl('inp-min-pitch') <> nil, InpEl('inp-min-pitch').value, '0'), 0)));
  LMaxP := Max(LMinP, Min(127, StrToIntDef(IfThen(InpEl('inp-max-pitch') <> nil, InpEl('inp-max-pitch').value, '127'), 127)));
  LSeed := Max(1, StrToIntDef(IfThen(InpEl('inp-seed') <> nil, InpEl('inp-seed').value, '4091'), 4091));
  LLabel := Trim(IfThen(InpEl('inp-commit-label') <> nil, InpEl('inp-commit-label').value, ''));

  LStartF := Max(0.0, Min(FMusicFrames - 1.0, Round(FSelStartSec * FSampleRate)));
  LEndF := Max(LStartF + 1.0, Min(FMusicFrames, Round(FSelEndSec * FSampleRate)));
  LB0 := SecToBarIndex(FSelStartSec + 0.005);
  LB1 := SecToBarIndex(Max(FSelStartSec + 0.01, FSelEndSec - 0.005));

  LParts := TJSArray.new(
    FTracks[0].TargetPaint, FTracks[1].TargetPaint, FTracks[2].TargetPaint,
    FTracks[3].TargetPaint, FTracks[4].TargetPaint, FTracks[5].TargetPaint);

  LCtrlParts := TJSArray.new;
  for I := 0 to 2 do
  begin
    LPartRow := TJSObject.new;
    if FTracks[I].TargetPaint then
    begin
      LPartRow['minimum_pitch'] := LMinP;
      LPartRow['maximum_pitch'] := LMaxP;
    end
    else
    begin
      LPartRow['minimum_pitch'] := 0;
      LPartRow['maximum_pitch'] := 127;
    end;
    LPartRow['activity_bias'] := IfThen(FTracks[I].TargetPaint, LActBias, 0);
    LPartRow['velocity_percent'] := 100;
    LPartRow['gate_percent'] := 100;
    LCtrlParts.push(LPartRow);
  end;

  LCtrl := TJSObject.new;
  LCtrl['guide'] := False;
  LCtrl['tonic_bias'] := LTonicBias;
  LCtrl['parts'] := LCtrlParts;

  LEdit := TJSObject.new;
  LEdit['start_frame'] := Trunc(LStartF);
  LEdit['end_frame'] := Trunc(LEndF);
  LEdit['parts'] := LParts;
  LEdit['harmony'] := LHarm;
  LEdit['rhythm'] := LRhy;
  LEdit['tonic'] := Trunc(JNum(FData, 'tonic', 0));
  LEdit['seed'] := LSeed;
  LEdit['controls'] := LCtrl;

  LGuide := '';
  if LActBias <> 0 then LGuide := LGuide + 'Density ' + IfThen(LActBias > 0, '+', '') + IntToStr(LActBias);
  if (LMinP > 0) or (LMaxP < 127) then
  begin
    if LGuide <> '' then LGuide := LGuide + ' · ';
    LGuide := LGuide + MidiLbl(LMinP) + '–' + MidiLbl(LMaxP);
  end;
  if LHarm then begin if LGuide <> '' then LGuide := LGuide + ' · '; LGuide := LGuide + 'Harmony'; end;
  if LRhy then begin if LGuide <> '' then LGuide := LGuide + ' · '; LGuide := LGuide + 'Rhythm'; end;

  LMeta := TJSObject.new;
  if LLabel <> '' then LMeta['label'] := LLabel;
  LMeta['start_bar'] := LB0;
  LMeta['end_bar'] := LB1;
  LMeta['mode'] := 'guided_inpaint';
  if LGuide <> '' then LMeta['guidance_summary'] := LGuide;

  LJobId := 'inpaint-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LProjId := JStr(FData, 'project_id', '');
  LSnapSha := JStr(FData, 'project_snapshot_sha256', '');

  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_regenerate';
  LWrite['project_id'] := LProjId;
  LWrite['project_revision'] := Trunc(JNum(FData, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := LSnapSha;
  LWrite['parent_job_id'] := FJobId;
  LWrite['parent_plan_sha256'] := LPlanSha;
  LWrite['note_edit'] := LEdit;
  LWrite['inpaint_meta'] := LMeta;
  if LLabel <> '' then LWrite['variant_label'] := LLabel;

  LEng := IfThen(SelEl('inp-engine-select') <> nil, SelEl('inp-engine-select').value, 'inherit');
  if LEng = 'studio' then
  begin
    LWrite['physical_strings'] := True;
    LWrite['physical_quality'] := 'studio';
  end
  else if LEng = 'draft' then
  begin
    LWrite['physical_strings'] := True;
    LWrite['physical_quality'] := 'draft';
  end
  else if (LEng = 'off') or (LEng = 'synth') then
    LWrite['physical_strings'] := False;

  if InpEl('inp-harm-guard') <> nil then
    LWrite['harmonic_clash_guard'] := InpEl('inp-harm-guard').checked;

  FSubmitting := True;
  SetPanelStatus('Re-imagining Bars ' + IntToStr(LB0 + 1) + '–' + IntToStr(LB1 + 1) + ' through WFC graph…', False, True);
  try
    LResp := await(TJSResponse, FFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      SetPanelStatus('Guided Inpaint rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FPendingJobId := JStr(LRespObj, 'job_id', LJobId);
    if InpEl('inp-seed') <> nil then InpEl('inp-seed').value := IntToStr(LSeed + 17);
    if Assigned(FOnJobSubmitted) then FOnJobSubmitted(FPendingJobId);
    SetPanelStatus('Queued ' + FPendingJobId + ' — will load automatically when rendered…', False, True);
  except
    on E: Exception do
      SetPanelStatus('Guided Inpaint error: ' + E.Message, True);
  end;
  FSubmitting := False;
end;

procedure TStudioInpaintWorkbench.SubmitSurgicalRevert(
  const ASourceJobId, ARevertedJobId, AMode, ALabel: String;
  const AStartFrame, AEndFrame: Double; const AStartBar, AEndBar: Integer;
  const AParts: array of Boolean);
var
  LPartsArr: TJSArray;
  LRevObj, LMeta, LWrite, LRespObj: TJSObject;
  LResp: TJSResponse;
  LJobId, LPlanSha: String;
  I: Integer;
begin
  if FSubmitting or (FData = nil) then Exit;
  LPlanSha := JStr(FData, 'plan_sha256', '');
  if (LPlanSha = '') or (ASourceJobId = '') then Exit;

  LPartsArr := TJSArray.new;
  for I := 0 to 5 do
    if I <= High(AParts) then LPartsArr.push(AParts[I]) else LPartsArr.push(False);

  LRevObj := TJSObject.new;
  LRevObj['source_job_id'] := ASourceJobId;
  LRevObj['start_frame'] := Trunc(Max(0.0, Min(FMusicFrames - 1.0, AStartFrame)));
  LRevObj['end_frame'] := Trunc(Max(AStartFrame + 1.0, Min(FMusicFrames, AEndFrame)));
  LRevObj['parts'] := LPartsArr;
  if ARevertedJobId <> '' then LRevObj['reverted_job_id'] := ARevertedJobId;
  LRevObj['mode'] := AMode;

  LMeta := TJSObject.new;
  LMeta['label'] := Copy(ALabel, 1, 80);
  LMeta['start_bar'] := Max(0, AStartBar);
  LMeta['end_bar'] := Max(AStartBar, AEndBar);
  LMeta['mode'] := AMode;

  LJobId := 'revert-' + IntToStr(Round(TJSDate.now)) + '-' + IntToStr(Random(999999));
  LWrite := TJSObject.new;
  LWrite['format'] := 'pythian.studio.job.write.v1';
  LWrite['job_id'] := LJobId;
  LWrite['kind'] := 'instrumental_regenerate';
  LWrite['project_id'] := JStr(FData, 'project_id', '');
  LWrite['project_revision'] := Trunc(JNum(FData, 'project_revision', 1));
  LWrite['project_snapshot_sha256'] := JStr(FData, 'project_snapshot_sha256', '');
  LWrite['parent_job_id'] := FJobId;
  LWrite['parent_plan_sha256'] := LPlanSha;
  LWrite['revert_edit'] := LRevObj;
  LWrite['inpaint_meta'] := LMeta;
  LWrite['variant_label'] := Copy(ALabel, 1, 80);

  FSubmitting := True;
  SetPanelStatus('Creating non-destructive revert: ' + ALabel + '…', False, True);
  try
    LResp := await(TJSResponse, FFetch('/api/studio/job', 'POST', TJSJSON.stringify(LWrite)));
    if not LResp.ok then
    begin
      SetPanelStatus('Revert rejected (HTTP ' + IntToStr(LResp.status) + '): ' +
        Trim(String(await(JSValue, LResp.text))), True);
      Exit;
    end;
    LRespObj := TJSObject(await(JSValue, LResp.json));
    FPendingJobId := JStr(LRespObj, 'job_id', LJobId);
    if Assigned(FOnJobSubmitted) then FOnJobSubmitted(FPendingJobId);
    SetPanelStatus('Queued non-destructive revert ' + FPendingJobId + '…', False, True);
  except
    on E: Exception do
      SetPanelStatus('Revert error: ' + E.Message, True);
  end;
  FSubmitting := False;
end;

procedure TStudioInpaintWorkbench.OpenJob(const AJobId: String; const AForceReload: Boolean);
var
  LResp: TJSResponse;
  LObj, LPartObj, LSpanObj, LPhys: TJSObject;
  LParts, LSpans: TJSArray;
  I, S: Integer;
  LAnyStemBytes: Boolean;
begin
  if Trim(AJobId) = '' then Exit;
  if (not AForceReload) and (FJobId = AJobId) and (FData <> nil) then
  begin
    RenderAll;
    if FVoxel <> nil then FVoxel.Render;
    Exit;
  end;

  PauseAudio;
  FJobId := AJobId;
  FLoading := True;
  FSelectedBlamePart := -1;
  FSelectedBlameSpanIdx := -1;
  SetPanelStatus('Loading multi-track score, 3D WFC voxel lattice & Git-Blame history…', False, True);

  try
    LResp := await(TJSResponse, FFetch('/api/studio/inpaint-history?job=' + encodeURIComponent(AJobId), 'GET', ''));
    if not LResp.ok then
    begin
      SetPanelStatus('Could not load Guided Inpaint session (HTTP ' + IntToStr(LResp.status) + ').', True);
      FLoading := False;
      Exit;
    end;
    LObj := TJSObject(await(JSValue, LResp.json));
    if FJobId <> AJobId then Exit;
    FData := LObj;
    FLoading := False;

    FDurationSec := Max(1.0, JNum(FData, 'duration_sec', 32.0));
    FMusicFrames := Max(1.0, JNum(FData, 'music_frames', 48000.0 * 32.0));
    FSampleRate := Max(1.0, JNum(FData, 'sample_rate', 48000.0));
    FBpm := Max(40, Trunc(JNum(FData, 'tempo_bpm', 116)));
    FBarCount := Max(1, Trunc(JNum(FData, 'bar_count', 8)));

    FViewStartSec := 0.0;
    FViewEndSec := FDurationSec;
    // Default selection: 2 bars near the middle or Bars 1-4 if short
    if FBarCount >= 6 then
    begin
      FSelStartSec := BarStartSec(2);
      FSelEndSec := BarEndSec(Min(FBarCount - 1, 5));
    end
    else
    begin
      FSelStartSec := 0.0;
      FSelEndSec := BarEndSec(Min(FBarCount - 1, 1));
    end;
    FPlayOffsetSec := FSelStartSec;

    LAnyStemBytes := False;
    LParts := JArr(FData, 'parts');
    for I := 0 to 5 do
    begin
      FTracks[I].Patch := '';
      FTracks[I].WavBytes := 0;
      SetLength(FTracks[I].BlameSpans, 0);
      if (LParts <> nil) and (I < LParts.Length) and isObject(LParts[I]) then
      begin
        LPartObj := TJSObject(LParts[I]);
        FTracks[I].Patch := JStr(LPartObj, 'patch', '');
        FTracks[I].WavBytes := JNum(LPartObj, 'wav_bytes', 0);
        if FTracks[I].WavBytes > 0 then LAnyStemBytes := True;
        LSpans := JArr(LPartObj, 'blame_spans');
        if LSpans <> nil then
        begin
          SetLength(FTracks[I].BlameSpans, LSpans.Length);
          for S := 0 to LSpans.Length - 1 do
          begin
            LSpanObj := TJSObject(LSpans[S]);
            FTracks[I].BlameSpans[S].StartCell := Trunc(JNum(LSpanObj, 'start_cell', 0));
            FTracks[I].BlameSpans[S].EndCell := Trunc(JNum(LSpanObj, 'end_cell', 0));
            FTracks[I].BlameSpans[S].StartFrame := JNum(LSpanObj, 'start_frame', 0);
            FTracks[I].BlameSpans[S].EndFrame := JNum(LSpanObj, 'end_frame', 0);
            FTracks[I].BlameSpans[S].StartSec := JNum(LSpanObj, 'start_sec', 0);
            FTracks[I].BlameSpans[S].EndSec := JNum(LSpanObj, 'end_sec', 0);
            FTracks[I].BlameSpans[S].StartBar := Trunc(JNum(LSpanObj, 'start_bar', 0));
            FTracks[I].BlameSpans[S].EndBar := Trunc(JNum(LSpanObj, 'end_bar', 0));
            FTracks[I].BlameSpans[S].RevIndex := Trunc(JNum(LSpanObj, 'rev_index', 0));
            FTracks[I].BlameSpans[S].JobId := JStr(LSpanObj, 'job_id', '');
            FTracks[I].BlameSpans[S].ParentJobId := JStr(LSpanObj, 'parent_job_id', '');
            FTracks[I].BlameSpans[S].OpKind := JStr(LSpanObj, 'op_kind', 'origin');
            FTracks[I].BlameSpans[S].LabelText := JStr(LSpanObj, 'label', '');
            FTracks[I].BlameSpans[S].Seed := Trunc(JNum(LSpanObj, 'seed', 0));
            FTracks[I].BlameSpans[S].ColorIndex := Trunc(JNum(LSpanObj, 'color_index', 0));
            FTracks[I].BlameSpans[S].CanRevert := JBool(LSpanObj, 'can_revert', False);
          end;
        end;
      end;
    end;
    FHasStems := LAnyStemBytes;

    // Sync Harmonic Guard checkbox & Physical engine default from active revision
    if InpEl('inp-harm-guard') <> nil then
      InpEl('inp-harm-guard').checked := JBool(FData, 'harmonic_clash_guard', False);
    LPhys := JObj(FData, 'physical_modeling');
    if (SelEl('inp-engine-select') <> nil) and (LPhys <> nil) then
      SelEl('inp-engine-select').value := 'inherit';

    // Load reused 3D Voxel Graph near the top!
    EnsureVoxel;
    if FVoxel <> nil then
    begin
      FVoxel.LoadFromXRay(FData, JObj(FData, 'score'), nil, nil, nil, nil, nil);
      FVoxel.SetBlameData(JArr(FData, 'blame_cells'), JArr(FData, 'commits'), FShowBlame);
      FVoxel.UpdatePlayback(FPlayOffsetSec, False);
      SyncVoxelState;
      FVoxel.Render;
    end;

    SetPanelStatus('Ready · Drag any track lane to select bars, arm Paint, and click Re-Imagine Selection.', False, False);
    RenderAll;

    // Kick off non-blocking parallel Web Audio 6-stem decoding + waveform peak extraction!
    Inc(FAudioLoadGen);
    LoadAllStemBuffers(AJobId, FAudioLoadGen);
    if FVisible then StartRaf;
  except
    on E: Exception do
    begin
      FLoading := False;
      SetPanelStatus('Failed to load Guided Inpaint: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioInpaintWorkbench.SetVisible(const AVisible: Boolean);
begin
  FVisible := AVisible;
  if not AVisible then
  begin
    PauseAudio;
    StopRaf;
  end
  else
  begin
    EnsureVoxel;
    if FVoxel <> nil then FVoxel.Render;
    FNeedsRedraw := True;
    StartRaf;
  end;
end;

procedure TStudioInpaintWorkbench.PauseAudio;
begin
  if FIsPlaying then
  begin
    StopAudioSources(True);
    if FVoxel <> nil then FVoxel.UpdatePlayback(FPlayOffsetSec, False);
    UpdateTransportHud;
  end;
end;

procedure TStudioInpaintWorkbench.NotifyExternalJobCompleted(const AJobId: String);
begin
  if (FPendingJobId <> '') and (AJobId = FPendingJobId) then
  begin
    FPendingJobId := '';
    SetPanelStatus('Completed ' + AJobId + ' — loaded new revision as HEAD!', False, False);
    if Assigned(FOnSwitchJob) then FOnSwitchJob(AJobId)
    else OpenJob(AJobId, True);
  end;
end;

end.
