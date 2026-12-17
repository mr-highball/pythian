(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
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
  pythian.studio.monitor,
  pythian.studio.voxel3d;

type
  TInpaintFetchFunc = function(const AUrl, AMethod, ABody: String): TJSPromise of object;
  TInpaintJobSubmittedProc = procedure(const AJobId, ARequest: String) of object;
  TInpaintSwitchJobProc = procedure(const AJobId: String) of object;
  TInpaintPlaybackClock = function(const AJobId: String): Double of object;
  TInpaintToastProc = procedure(const AMsg: String; const AIsError: Boolean) of object;

  { Dedicated Pure-Pascal Multi-Track Guided Inpainting Studio:
    - Reuses TStudioVoxelLattice3D docked right near the top with live selection cage,
      per-track mute dimming, playhead curtain, and 3D git-blame coloring.
    - 6-Track DAW Explorer & Live Web Audio Stem Mixer (Mute, Solo, Gain, Scrub, Loop Sel,
      Zoom In/Out/Fit/Full, Ctrl+Wheel zoom, Overview Minimap, Stem Waveforms + Piano Roll).
    - Non-destructive versioned WFC Guided Inpainting (depth up to 24) with true Git-Blame
      per track/bar AND surgical per-edit / per-track / snapshot non-destructive Revert! }
  TWfcSubmissionRec = record
    SubmittedJobId: String;
    ParentJobId: String;
    PlanSha: String;
    ScriptText: String;
    DraftRevAtSubmit: Integer;
  end;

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
        Gain, TakeGain: Double;
        Tag: String;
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
      FPendingParentJobId: String;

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
      FMixerView, FMixerScrubbing, FMixerFollow, FCompareLevels, FBufferPending: Boolean;
      FPlaybackClock: TInpaintPlaybackClock;
      FMixerStart, FDecodedDuration: Double;
      FMixerLoopJob: String;
      FMixerFrom, FMixerTo: Double;
      FShowBlame: Boolean;
      FVoxelExpanded: Boolean;
      FHasStems: Boolean;

      // Per-part tracks & Web Audio 6-stem engine
      FTracks: array[0..5] of TPartTrackState;
      FAudioCtx: TMonitorContext;
      FMasterGainNode: TWebAudioGainNode;
      FGainNodes: array[0..5] of TWebAudioGainNode;
      FActiveSources: array[0..5] of JSValue;
      FMasterFallbackBuf: JSValue;
      FMasterFallbackSrc: JSValue;
      FMasterFallbackGain: TWebAudioGainNode;
      FIsPlaying: Boolean;
      FPlayOffsetSec: Double;
      FPlayStartedCtxTime: Double;
      FAudioLoadGen: Integer;
      FWfcGraph: TJSObject;
      FWfcInspRole: String;
      FWfcInspPassId: String;
      FWfcInspBar: Integer;
      FWfcInspStep: Integer;
      FWfcGraphReqSeq: Integer;
      FWfcEvalReqSeq: Integer;
      FWfcApplyReqSeq: Integer;
      FWfcDraftRev: Integer;
      FSeekSeq: Integer;
      FWfcFollowTransport: Boolean;
      FWfcLastSyncedBar: Integer;
      FWfcLastSyncedStep: Integer;
      FWfcLastSyncMs: Double;
      FWfcLastEval: TJSObject;
      FWfcEvalDraftRev: Integer;
      FWfcEvalScript: String;
      FWfcSelectedBridgeIdx: Integer;
      FWfcSubmissions: array of TWfcSubmissionRec;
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
    function TransportDuration: Double;
    function MixerLoopActive: Boolean;
    function MixerPosition(const ASec: Double): Double;
    function MixerSeekTime: Double;
    procedure UpdateMixerRange;
    procedure ClearStemBuffers;
    procedure StartPlaybackFrom(const AOffsetSec: Double);
    procedure TogglePlay;
    procedure SeekToSec(const ASec: Double; const ARestartIfPlaying: Boolean = True);
    procedure SyncLevelComparison;
    procedure UpdateAudioGains;
    procedure ResetMixer;
    procedure DockMixer;
    function MixerKey: String;
    function MixerSettings: TJSObject;
    function ApplyMixerSettings(const AState: TJSObject): Boolean;
    procedure RecallMixer;
    procedure RememberMixer(const AExplicit: Boolean);
    procedure LoadAllStemBuffers(const AJobId: String; const AGen: Integer); async;
    function MixerAsset(const AJob, AHistory: TJSObject; const APart: Integer): TJSObject;
    function MixerBufferMatches(const AAsset: TJSObject; const ATag: String; const ABuffer: JSValue): Boolean;
    procedure FetchOneStem(const AJobId: String; const APart, AGen: Integer; const AAsset: TJSObject); async;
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

    // Milestone 5 WFC Graph Inspector, Sections Strip & Direction Script Console
    procedure RenderCompositionSections;
    procedure SyncWfcToTransportSec(const ASec: Double; const AForce: Boolean = False);
    procedure LoadWfcGraphSnapshot(const ABar, AStep: Integer; const ARole: String;
      const APassId: String = ''); async;
    procedure RenderWfcGraphInspector;
    procedure RenderWfcBridgesPanel;
    procedure SelectWfcBridge(const AIdx: Integer);
    procedure AuditionBridgeWindow(const AStartSec, AEndSec: Double);
    procedure InsertBridgeDirective(const ALine: String; const AAutoEvaluate: Boolean = True);
    procedure KeepBridgeDiscovery(const ABr: TJSObject); async;
    procedure InsertWfcTemplate(const AKind: String);
    procedure RenderWfcEvaluation(const AEvalObj: TJSObject; const AStatusPrefix: String = '';
      const ADraftRev: Integer = -1; const ADraftScript: String = '');
    procedure ClearWfcEvaluationUI;
    function IsCurrentWfcDraft(const AJobId, APlanSha, ASubmitScript: String; const ASubmitRev: Integer): Boolean;
    procedure RelaxLastHardLockAndRecheck;
    procedure EvaluateWfcDirections; async;
    procedure ApplyWfcDirections; async;
    function WfcDraftKeyFor(const AJobId, APlanSha: String): String;
    function WfcDraftKey: String;
    function ReadWfcDraftFor(const AJobId, APlanSha: String; out AScript: String; out ARev: Integer): Boolean; overload;
    function ReadWfcDraftFor(const AJobId, APlanSha: String; out AScript: String; out ARev: Integer; out ACleared: Boolean): Boolean; overload;
    function MaxWfcSubmittedRevFor(const AParentJobId, APlanSha: String): Integer;
    procedure SaveWfcDraftFor(const AJobId, APlanSha, AScript: String; const AForceRev: Integer = -1);
    procedure SaveWfcDraft;
    procedure RestoreWfcDraft;
    procedure ClearWfcDraftFor(const AJobId, APlanSha: String);
    procedure ClearWfcDraft;
    procedure RecordWfcSubmission(const AJobId, AParentJobId, APlanSha, AScript: String; const ADraftRev: Integer);
    function TakeWfcSubmission(const AJobId: String; out ARec: TWfcSubmissionRec): Boolean;
  public
    constructor Create(const AFetch: TInpaintFetchFunc;
      const AOnJobSubmitted: TInpaintJobSubmittedProc;
      const AOnSwitchJob: TInpaintSwitchJobProc;
      const AOnToast: TInpaintToastProc);
    destructor Destroy; override;
    procedure OpenJob(const AJobId: String; const AForceReload: Boolean = False); async;
    procedure SubmitSurgicalRevert(const ASourceJobId, ARevertedJobId, AMode, ALabel: String;
      const AStartFrame, AEndFrame: Double; const AStartBar, AEndBar: Integer;
      const AParts: array of Boolean); async;
    procedure SetMixerView(const AMixer: Boolean; const AStart: Double);
    procedure SetMixerLoop(const AJobId: String; const AStart, AStop: Double);
    function PlayingMixerTime(const AJobId: String): Double;
    function MixerCue(const AJob: String): Double;
    procedure FollowPlayingTake;
    property PlaybackClock: TInpaintPlaybackClock read FPlaybackClock write FPlaybackClock;
    procedure SetVisible(const AVisible: Boolean);
    procedure PauseAudio;
    procedure PersistDrafts;
    procedure NotifyRevisionFinished(const AJobId: String; const AReady: Boolean);
    property ActiveJobId: String read FJobId;
    property PendingJobId: String read FPendingJobId;
  end;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  pythian.music.directions,
  pythian.studio.audition,
  pythian.studio.workspace,
  pythian.studio.webaudio;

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
begin
  Result := PlaybackClockText(ASec, True);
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
  FMixerStart := -1;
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
    FTracks[I].TakeGain := 1.0;
    FTracks[I].Muted := False;
    FTracks[I].Solo := False;
    FTracks[I].TargetPaint := (I = 2); // Default Lead armed for quick guided inpaint
    FTracks[I].Loaded := False;
    FTracks[I].Loading := False;
  end;

  BindDom;
end;

destructor TStudioInpaintWorkbench.Destroy;
begin
  Inc(FAudioLoadGen);
  StopRaf;
  StopAudioSources(False);
  ReleaseMonitorGain(FMasterGainNode);
  if (FAudioCtx <> nil) and (FAudioCtx.state <> 'closed') then FAudioCtx.close;
  inherited Destroy;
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

  // One listener survives header rebuilds. Keep live gain gestures on the
  // same range element and update its numeric label without interrupting drag.
  OnEvt(El('inpaint-track-headers'), 'input', procedure(AE: TJSEvent)
  var
    LInput: TJSHTMLInputElement;
    LIdx, LValue: Integer;
  begin
    LInput := TJSHTMLInputElement(AE.target);
    if not LInput.hasAttribute('data-g') then Exit;
    LIdx := StrToIntDef(LInput.getAttribute('data-g'), -1);
    if (LIdx < 0) or (LIdx > High(FTracks)) then Exit;
    LValue := Max(0, Min(125, StrToIntDef(LInput.value, 100)));
    FCompareLevels := False;
    FTracks[LIdx].Gain := LValue / 100.0;
    LInput.setAttribute('aria-valuetext', IntToStr(LValue) + ' percent');
    El('mixer-level-' + IntToStr(LIdx)).textContent := IntToStr(LValue) + '%';
    UpdateAudioGains;
  end);
  OnEvt(El('inpaint-track-headers'), 'change', procedure(AE: TJSEvent)
  begin
    if TJSHTMLElement(AE.target).hasAttribute('data-g') then RememberMixer(False);
  end);
  OnEvt(El('mixer-remember'), 'change', procedure(AE: TJSEvent) begin RememberMixer(True); end);
  OnEvt(El('inpaint-track-headers'), 'click', procedure(AE: TJSEvent)
  var
    LButton, LNext: TJSHTMLElement;
    LAttr: String;
    LIdx, K: Integer;
  begin
    LButton := TJSHTMLElement(AE.target);
    if LButton.hasAttribute('data-m') then LAttr := 'data-m'
    else if LButton.hasAttribute('data-s') then LAttr := 'data-s'
    else if LButton.hasAttribute('data-p') then LAttr := 'data-p'
    else if LButton.hasAttribute('data-blame-part') then LAttr := 'data-blame-part'
    else Exit;
    LIdx := StrToIntDef(LButton.getAttribute(LAttr), -1);
    if (LIdx < 0) or (LIdx > High(FTracks)) then Exit;
    if LAttr = 'data-blame-part' then
    begin
      for K := 0 to High(FTracks[LIdx].BlameSpans) do
        if FTracks[LIdx].BlameSpans[K].RevIndex > 0 then
        begin
          FSelectedBlamePart := LIdx;
          FSelectedBlameSpanIdx := K;
          RenderBlameInspector;
          FNeedsRedraw := True;
          Exit;
        end;
      if Assigned(FOnToast) then FOnToast(FTracks[LIdx].Name + ' still uses the original take.', False);
      Exit;
    end;
    if LAttr = 'data-p' then
    begin
      FTracks[LIdx].TargetPaint := not FTracks[LIdx].TargetPaint;
      RenderSelectionSummary;
      SyncVoxelState;
    end
    else
    begin
      if LAttr = 'data-m' then FTracks[LIdx].Muted := not FTracks[LIdx].Muted
      else FTracks[LIdx].Solo := not FTracks[LIdx].Solo;
      RememberMixer(False);
      UpdateAudioGains;
    end;
    RenderTrackHeaders;
    LNext := TJSHTMLElement(El('inpaint-track-headers').querySelector('[' + LAttr + '="' + IntToStr(LIdx) + '"]'));
    if LNext <> nil then LNext.focus;
    FNeedsRedraw := True;
  end);
  OnClick('btn-mixer-compare', procedure(AE: TJSEvent)
  begin
    if not FMixerView or not FHasStems or (FStemsLoadedCount = 0) then Exit;
    FCompareLevels := not FCompareLevels;
    UpdateAudioGains;
  end);
  OnClick('btn-mixer-reset', procedure(AE: TJSEvent)
  begin
    ResetMixer;
    RememberMixer(False);
    UpdateAudioGains;
    RenderTrackHeaders;
    FNeedsRedraw := True;
  end);
  OnEvt(InpEl('mixer-seek'), 'input', procedure(AE: TJSEvent)
  begin
    FMixerScrubbing := True;
    El('mixer-seek-time').textContent := FmtSecMs(MixerSeekTime);
  end);
  OnEvt(InpEl('mixer-seek'), 'change', procedure(AE: TJSEvent)
  begin
    FMixerScrubbing := False;
    SeekToSec(MixerSeekTime, FIsPlaying);
  end);
  OnEvt(InpEl('mixer-seek'), 'pointercancel', procedure(AE: TJSEvent)
  begin
    FMixerScrubbing := False;
    UpdateTransportHud;
  end);

  // Transport & Zoom Toolbar
  OnClick('btn-inp-play', procedure(AE: TJSEvent) begin TogglePlay; end);
  OnClick('btn-inp-stop', procedure(AE: TJSEvent)
  begin
    FMixerFollow := False;
    StopAudioSources(False);
    FPlayOffsetSec := IfThen(FLoopSelection and not FMixerView, FSelStartSec, MixerPosition(0.0));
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
  OnClick('btn-inp-pan-left', procedure(AE: TJSEvent)
  var LSpan, LShift: Double;
  begin
    LSpan := Max(0.5, FViewEndSec - FViewStartSec);
    if LSpan >= FDurationSec - 0.05 then Exit;
    LShift := LSpan * 0.25;
    FViewStartSec := Max(0.0, FViewStartSec - LShift);
    FViewEndSec := Min(FDurationSec, FViewStartSec + LSpan);
    FNeedsRedraw := True;
  end);
  OnClick('btn-inp-pan-right', procedure(AE: TJSEvent)
  var LSpan, LShift: Double;
  begin
    LSpan := Max(0.5, FViewEndSec - FViewStartSec);
    if LSpan >= FDurationSec - 0.05 then Exit;
    LShift := LSpan * 0.25;
    FViewEndSec := Min(FDurationSec, FViewEndSec + LShift);
    FViewStartSec := Max(0.0, FViewEndSec - LSpan);
    FNeedsRedraw := True;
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

  // Milestone 5 WFC Graph Inspector & Direction Console controls
  FWfcInspRole := 'lead';
  FWfcInspPassId := '';
  FWfcInspBar := 0;
  FWfcInspStep := 0;
  FWfcGraphReqSeq := 0;
  FSeekSeq := 0;
  FWfcFollowTransport := True;
  FWfcLastSyncedBar := -1;
  FWfcLastSyncedStep := -1;
  FWfcLastSyncMs := 0.0;
  OnClick('btn-wfc-follow-transport', procedure(AE: TJSEvent)
  var LBtn: TJSHTMLElement;
  begin
    FWfcFollowTransport := not FWfcFollowTransport;
    LBtn := El('btn-wfc-follow-transport');
    if LBtn <> nil then
    begin
      SetCls(LBtn, 'active', FWfcFollowTransport);
      LBtn.setAttribute('aria-pressed', IfThen(FWfcFollowTransport, 'true', 'false'));
    end;
    if FWfcFollowTransport then
      SyncWfcToTransportSec(CurrentPlaySec, True);
  end);
  OnClick('btn-wfc-insp-refresh', procedure(AE: TJSEvent)
  var LBar, LStep: Integer; LRole: String;
  begin
    LBar := Max(0, StrToIntDef(InpEl('wfc-insp-bar').value, 1) - 1);
    LStep := Max(0, Min(7, StrToIntDef(InpEl('wfc-insp-step').value, 1) - 1));
    LRole := 'lead';
    if SelEl('wfc-insp-role') <> nil then LRole := SelEl('wfc-insp-role').value;
    LoadWfcGraphSnapshot(LBar, LStep, LRole);
  end);
  OnEvt(SelEl('wfc-insp-role'), 'change', procedure(AE: TJSEvent)
  var LBar, LStep: Integer; LRole: String;
  begin
    LBar := Max(0, StrToIntDef(InpEl('wfc-insp-bar').value, 1) - 1);
    LStep := Max(0, Min(7, StrToIntDef(InpEl('wfc-insp-step').value, 1) - 1));
    LRole := SelEl('wfc-insp-role').value;
    LoadWfcGraphSnapshot(LBar, LStep, LRole);
  end);
  OnClick('btn-wfc-sync-sel', procedure(AE: TJSEvent)
  var LBar: Integer; LRole: String;
  begin
    LBar := Max(0, SecToBarIndex(FSelStartSec));
    if InpEl('wfc-insp-bar') <> nil then InpEl('wfc-insp-bar').value := IntToStr(LBar + 1);
    if InpEl('wfc-insp-step') <> nil then InpEl('wfc-insp-step').value := '1';
    LRole := 'lead';
    if SelEl('wfc-insp-role') <> nil then LRole := SelEl('wfc-insp-role').value;
    LoadWfcGraphSnapshot(LBar, 0, LRole);
  end);
  OnClick('btn-wfc-tpl-prefer', procedure(AE: TJSEvent) begin InsertWfcTemplate('prefer'); end);
  OnClick('btn-wfc-tpl-lock', procedure(AE: TJSEvent) begin InsertWfcTemplate('lock'); end);
  OnClick('btn-wfc-tpl-rest', procedure(AE: TJSEvent) begin InsertWfcTemplate('rest'); end);
  OnClick('btn-wfc-tpl-forbid', procedure(AE: TJSEvent) begin InsertWfcTemplate('forbid'); end);
  OnClick('btn-wfc-evaluate', procedure(AE: TJSEvent) begin EvaluateWfcDirections; end);
  OnClick('btn-wfc-apply', procedure(AE: TJSEvent) begin ApplyWfcDirections; end);
  OnEvt(El('wfc-script-input'), 'input', procedure(AE: TJSEvent) begin SaveWfcDraft; end);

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
      if (AC) this.FAudioCtx = new AC();
    }
    if (this.FAudioCtx && this.FAudioCtx.state === 'suspended') {
      try { this.FAudioCtx.resume(); } catch (ex) {}
    }
  end;
  if FAudioCtx = nil then Exit;
  if FMasterGainNode = nil then
    FMasterGainNode := CreateMonitorGain(FAudioCtx, 0.95, nil, @PauseAudio);
  for I := 0 to High(FGainNodes) do
    if FGainNodes[I] = nil then
    begin
      FGainNodes[I] := FAudioCtx.createGain;
      FGainNodes[I].connect(FMasterGainNode);
    end;
  if FMasterFallbackGain = nil then
  begin
    FMasterFallbackGain := FAudioCtx.createGain;
    FMasterFallbackGain.connect(FMasterGainNode);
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
    FPlayOffsetSec := Max(0.0, Min(TransportDuration, LCur));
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

procedure TStudioInpaintWorkbench.SyncLevelComparison;
var
  I: Integer;
  LChanged: Boolean;
  LButton: TJSHTMLButtonElement;
  LHint: TJSHTMLElement;
  LText: String;
begin
  LChanged := False;
  if FMixerView and FHasStems and not FBufferPending and (FStemsLoadedCount > 0) then
    for I := 0 to High(FTracks) do
      if FTracks[I].Loaded and (FTracks[I].Gain <> FTracks[I].TakeGain) then LChanged := True;
  if not LChanged then FCompareLevels := False;
  LButton := TJSHTMLButtonElement(El('btn-mixer-compare'));
  if LButton = nil then Exit;
  LButton.disabled := not LChanged;
  SetCls(LButton, 'active', FCompareLevels);
  LText := IfThen(FCompareLevels, 'Hear my levels', 'Hear take levels');
  if LButton.textContent <> LText then LButton.textContent := LText;
  LHint := El('mixer-tip');
  if LHint = nil then Exit;
  if FBufferPending then
    LText := 'Loading the six parts together…'
  else if FCompareLevels then
    LText := 'Using the original stem levels. Mute and solo still apply.'
  else if not FHasStems and (FMasterFallbackBuf = nil) then
    LText := 'Audio unavailable. Reopen the take to try again.'
  else if not FHasStems then
    LText := 'Playing the saved mix. Studio could not verify all six parts together.'
  else
    LText := 'M mutes a part. S solos it. The saved audio stays unchanged.';
  if LHint.textContent <> LText then LHint.textContent := LText;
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

  SyncLevelComparison;
  LUseStems := FHasStems and (FStemsLoadedCount > 0);
  for I := 0 to 5 do
  begin
    if FTracks[I].Muted or (LAnySolo and (not FTracks[I].Solo)) then
      LGain := 0.0
    else if FCompareLevels then
      LGain := FTracks[I].TakeGain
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
  function StartSource(const ABuffer: JSValue; const AGain: TWebAudioGainNode): TWebAudioBufferSourceNode;
  begin
    Result := TWebAudioContext(FAudioCtx).createBufferSource;
    Result.buffer := TWebAudioBuffer(ABuffer);
    if MixerLoopActive then
    begin
      Result.loopStart := FMixerFrom;
      Result.loopEnd := FMixerTo;
      Result.loop := True;
    end;
    Result.connect(AGain);
    Result.start(FPlayStartedCtxTime, LOff);
  end;
begin
  if not FVisible or FBufferPending then Exit;
  EnsureAudioCtx;
  if FMasterGainNode = nil then Exit;
  StopAudioSources(False);
  LOff := Max(0.0, Min(Max(0.0, TransportDuration - 1.0 / FSampleRate), AOffsetSec));
  LOff := MixerPosition(LOff);
  FPlayOffsetSec := LOff;

  LAnyLoaded := FHasStems and (FStemsLoadedCount = Length(FTracks));
  if (not LAnyLoaded) and (FMasterFallbackBuf = nil) then
  begin
    if Assigned(FOnToast) then
      FOnToast('Still loading stem audio buffers — one second…', False);
    Exit;
  end;

  UpdateAudioGains;
  { Schedule each part on the same clock. Range playback continues
    between UI frames even when the browser throttles drawing. }
  FPlayStartedCtxTime := TWebAudioContext(FAudioCtx).currentTime + 0.015;
  try
    if LAnyLoaded then
    begin
      for I := 0 to 5 do
        if FTracks[I].Loaded then
          FActiveSources[I] := StartSource(FTracks[I].AudioBuf, FGainNodes[I]);
    end
    else
      FMasterFallbackSrc := StartSource(FMasterFallbackBuf, FMasterFallbackGain);
  except
    StopAudioSources(False);
    if Assigned(FOnToast) then FOnToast('Could not start the audio preview.', True);
    Exit;
  end;

  FIsPlaying := FMasterFallbackSrc <> nil;
  for I := 0 to High(FActiveSources) do
    if FActiveSources[I] <> nil then FIsPlaying := True;
  if FIsPlaying then PauseOtherPlayback(FMasterGainNode);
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
    LStart := -1;
    if FMixerView and FMixerFollow and Assigned(FPlaybackClock) then LStart := FPlaybackClock(FJobId);
    if LStart < 0 then LStart := FPlayOffsetSec;
    if FLoopSelection and not FMixerView and ((LStart < FSelStartSec - 0.05) or (LStart >= FSelEndSec - 0.05)) then
      LStart := FSelStartSec;
    StartPlaybackFrom(LStart);
  end;
end;

procedure TStudioInpaintWorkbench.SeekToSec(const ASec: Double; const ARestartIfPlaying: Boolean);
var
  LClamped: Double;
begin
  Inc(FSeekSeq);
  FMixerFollow := False;
  LClamped := MixerPosition(Max(0.0, Min(TransportDuration, ASec)));
  FPlayOffsetSec := LClamped;
  if FIsPlaying and ARestartIfPlaying then
    StartPlaybackFrom(LClamped)
  else
  begin
    if FVoxel <> nil then FVoxel.UpdatePlayback(LClamped, FIsPlaying);
    UpdateTransportHud;
    FNeedsRedraw := True;
  end;
  if (not FMixerView) and (FData <> nil) then
    SyncWfcToTransportSec(LClamped, False);
end;

function TStudioInpaintWorkbench.CurrentPlaySec: Double;
var
  LCtxNow: Double;
begin
  if not FIsPlaying then Exit(FPlayOffsetSec);
  LCtxNow := TWebAudioContext(FAudioCtx).currentTime;
  Result := FPlayOffsetSec + Max(0.0, LCtxNow - FPlayStartedCtxTime);
  if MixerLoopActive and (Result >= FMixerTo) then
    Result := FMixerFrom + Frac((Result - FMixerFrom) / (FMixerTo - FMixerFrom)) * (FMixerTo - FMixerFrom);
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

function TStudioInpaintWorkbench.MixerAsset(const AJob, AHistory: TJSObject;
  const APart: Integer): TJSObject;
var
  Saved, Mix, Part, Track: TJSObject;
  Outputs, Parts, Tracks: TJSArray;
  Rate, Frames: Double;
  Plan: String;
begin
  Result := nil;
  Saved := JObj(AJob, 'results');
  Plan := JStr(AHistory, 'plan_sha256');
  if (JStr(AJob, 'status') <> 'completed') or (JStr(AJob, 'job_id') = '') or
     (JStr(AJob, 'job_id') <> JStr(AHistory, 'job_id')) or not IsAuditionHash(Plan) or
     (Plan <> JStr(Saved, 'plan_sha256')) then Exit;
  Outputs := JArr(Saved, 'outputs');
  if (Outputs = nil) or (Outputs.length = 0) or not isObject(Outputs[0]) then Exit;
  Mix := TJSObject(Outputs[0]);
  Rate := JNum(Mix, 'sample_rate');
  Frames := JNum(Mix, 'frame_count');
  if (Rate <= 0) or (Frames < 1) or (Trunc(Rate) <> Rate) or (Trunc(Frames) <> Frames) or
     (Rate <> JNum(AHistory, 'sample_rate')) or (Frames < JNum(AHistory, 'music_frames')) or
     not IsAuditionHash(JStr(Mix, 'wav_sha256')) then Exit;
  if APart = 6 then Exit(Mix);
  Parts := JArr(Saved, 'parts');
  Tracks := JArr(AHistory, 'parts');
  if (APart < 0) or (APart > 5) or (Parts = nil) or (Tracks = nil) or
     (Parts.length <= APart) or (Tracks.length <= APart) or
     not isObject(Parts[APart]) or not isObject(Tracks[APart]) then Exit;
  Part := TJSObject(Parts[APart]);
  Track := TJSObject(Tracks[APart]);
  if (JNum(Part, 'part_index', -1) <> APart) or (JNum(Track, 'index', -1) <> APart) or
     (JNum(Part, 'wav_bytes') <> JNum(Track, 'wav_bytes')) or
     (JNum(Part, 'sample_rate') <> Rate) or (JNum(Part, 'frame_count') <> Frames) or
     not IsAuditionHash(JStr(Part, 'wav_sha256')) then Exit;
  Result := Part;
end;

function TStudioInpaintWorkbench.MixerBufferMatches(const AAsset: TJSObject;
  const ATag: String; const ABuffer: JSValue): Boolean;
var
  Buffer: TWebAudioBuffer;
  Rate: Double;
begin
  Result := False;
  if (ABuffer = nil) or not WavTagMatches(JStr(AAsset, 'wav_sha256'), ATag) then Exit;
  Rate := JNum(AAsset, 'sample_rate');
  Buffer := TWebAudioBuffer(ABuffer);
  { decodeAudioData can resample to the device clock. Allow one output
    frame of rounding, without allowing the source clocks to diverge. }
  Result := (Rate > 0) and (Buffer.sampleRate > 0) and
    (Buffer.numberOfChannels = JNum(AAsset, 'channels')) and
    (Abs(Buffer.length - JNum(AAsset, 'frame_count') * Buffer.sampleRate / Rate) <= 1);
end;

procedure TStudioInpaintWorkbench.FetchOneStem(const AJobId: String; const APart, AGen: Integer; const AAsset: TJSObject);
var
  LUrl: String;
  LResp: TJSResponse;
  LArrBuf, LDecBuf: JSValue;
  LTag: String;
begin
  if AAsset = nil then Exit;
  LUrl := AuditionAudioPath(AJobId, APart, '');
  if APart < 6 then FTracks[APart].Loading := True;
  try
    LResp := await(TJSResponse, FFetch(LUrl, 'GET', ''));
    if AGen <> FAudioLoadGen then Exit;
    if APart < 6 then FTracks[APart].Loading := False;
    if not LResp.ok or not LResp.headers.has('ETag') then Exit;
    LTag := LResp.headers.get('ETag');
    if not WavTagMatches(JStr(AAsset, 'wav_sha256'), LTag) then Exit;
    LArrBuf := await(JSValue, LResp.arrayBuffer);
    if AGen <> FAudioLoadGen then Exit;
    EnsureAudioCtx;
    LDecBuf := nil;
    if FAudioCtx <> nil then
      LDecBuf := await(JSValue, DecodeAudioBuf(FAudioCtx, LArrBuf));
    if (AGen <> FAudioLoadGen) or not MixerBufferMatches(AAsset, LTag, LDecBuf) then Exit;
    if APart = 6 then
    begin
      FMasterFallbackBuf := LDecBuf;
    end
    else
    begin
      FTracks[APart].Tag := LTag;
      FTracks[APart].AudioBuf := LDecBuf;
      FTracks[APart].Loaded := True;
      FTracks[APart].Loading := False;
      ExtractWaveformPeaks(APart, LDecBuf);
      Inc(FStemsLoadedCount);
    end;
    UpdateAudioGains;
    UpdateTransportHud;
    FNeedsRedraw := True;
  except
    on E: Exception do
    begin
      if AGen <> FAudioLoadGen then Exit;
      if APart < 6 then FTracks[APart].Loading := False;
      asm
        console.warn('[Pythian Inpaint] stem decode failed part=' + APart + ':', E);
      end;
    end;
  end;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.ClearStemBuffers;
var
  I: Integer;
begin
  FStemsLoadedCount := 0;
  FDecodedDuration := 0;
  SyncLevelComparison;
  FMasterFallbackBuf := nil;
  for I := 0 to 5 do
  begin
    FTracks[I].AudioBuf := nil;
    FTracks[I].Tag := '';
    FTracks[I].Loaded := False;
    FTracks[I].Loading := False;
    SetLength(FTracks[I].Peaks, 0);
  end;
end;

procedure TStudioInpaintWorkbench.LoadAllStemBuffers(const AJobId: String; const AGen: Integer);
var
  I: Integer;
  Response: TJSResponse;
  Job, Mix: TJSObject;
begin
  UpdateTransportHud;
  Job := nil;
  try
    Response := await(TJSResponse, FFetch('/api/studio/job?id=' + encodeURIComponent(AJobId), 'GET', ''));
    if Response.ok then Job := TJSObject(await(JSValue, Response.json));
  except
    Job := nil;
  end;
  if AGen <> FAudioLoadGen then Exit;
  if JStr(Job, 'job_id') <> AJobId then Job := nil;
  Mix := MixerAsset(Job, FData, 6);
  { Check the saved job against the history and each returned WAV before
    exposing the controls. Decode sequentially to bound transient memory. }
  if FHasStems and (Mix <> nil) then
  begin
    for I := 0 to 5 do
    begin
      if AGen <> FAudioLoadGen then Exit;
      if FTracks[I].WavBytes <= 0 then Break;
      await(JSValue, FetchOneStem(AJobId, I, AGen, MixerAsset(Job, FData, I)));
      if FStemsLoadedCount <> I + 1 then Break;
    end;
  end;
  if AGen <> FAudioLoadGen then Exit;
  { A partial group cannot stand in for the saved performance. }
  FHasStems := FStemsLoadedCount = Length(FTracks);
  if FHasStems then
  begin
    FDecodedDuration := TWebAudioBuffer(FTracks[0].AudioBuf).duration;
    for I := 1 to High(FTracks) do
      if Abs(TWebAudioBuffer(FTracks[I].AudioBuf).duration - FDecodedDuration) > 1.0 / FSampleRate then
        FHasStems := False;
  end;
  if not FHasStems then
  begin
    ClearStemBuffers;
    if Mix <> nil then await(JSValue, FetchOneStem(AJobId, 6, AGen, Mix));
    if AGen <> FAudioLoadGen then Exit;
    if FMasterFallbackBuf <> nil then FDecodedDuration := TWebAudioBuffer(FMasterFallbackBuf).duration;
  end;
  FBufferPending := False;
  if FMixerView then
  begin
    if FMixerFollow and (FMixerStart >= 0) then FPlayOffsetSec := Min(FMixerStart, TransportDuration);
    FPlayOffsetSec := MixerPosition(FPlayOffsetSec);
    UpdateMixerRange;
  end;
  RecallMixer;
  UpdateAudioGains;
  RenderTrackHeaders;
  UpdateTransportHud;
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
    if FLoopSelection and not FMixerView and (FSelEndSec > FSelStartSec + 0.05) and (LCur >= FSelEndSec) then
    begin
      StartPlaybackFrom(FSelStartSec);
      LCur := FSelStartSec;
    end
    else if LCur >= TransportDuration then
    begin
      StopAudioSources(False);
      FPlayOffsetSec := IfThen(FLoopSelection and not FMixerView, FSelStartSec, MixerPosition(0.0));
      LCur := FPlayOffsetSec;
    end;
    if FVoxel <> nil then FVoxel.UpdatePlayback(LCur, FIsPlaying);
    if (not FMixerView) and (FData <> nil) and (ATimeMs - FWfcLastSyncMs >= 300.0) then
    begin
      FWfcLastSyncMs := ATimeMs;
      SyncWfcToTransportSec(LCur, False);
    end;
    UpdateTransportHud;
    FNeedsRedraw := True;
  end;

  if (FVoxel <> nil) and not FMixerView then
    FVoxel.Tick(LDt);

  if FNeedsRedraw and not FMixerView then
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
  LBars, LWfcStarts: TJSArray;
  LB: Integer;
begin
  LWfcStarts := JArr(FWfcGraph, 'bar_start_secs');
  if (LWfcStarts <> nil) and (LWfcStarts.Length > 0) then
  begin
    LB := Max(0, Min(LWfcStarts.Length - 1, ABarIdx));
    Exit(Double(LWfcStarts[LB]));
  end;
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
  LBars, LWfcEnds: TJSArray;
  LB: Integer;
begin
  LWfcEnds := JArr(FWfcGraph, 'bar_end_secs');
  if (LWfcEnds <> nil) and (LWfcEnds.Length > 0) then
  begin
    LB := Max(0, Min(LWfcEnds.Length - 1, ABarIdx));
    Exit(Double(LWfcEnds[LB]));
  end;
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
  LBars, LWfcEnds: TJSArray;
  I: Integer;
  LEnd: Double;
begin
  LWfcEnds := JArr(FWfcGraph, 'bar_end_secs');
  if (LWfcEnds <> nil) and (LWfcEnds.Length > 0) then
  begin
    for I := 0 to LWfcEnds.Length - 1 do
      if ASec < Double(LWfcEnds[I]) - 1e-4 then Exit(I);
    Exit(LWfcEnds.Length - 1);
  end;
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
      ' · ' + FmtSecMs(LCur) + ' / ' + FmtSecMs(TransportDuration) + ' · ' + IntToStr(FBpm) + ' BPM';

  if FMixerView and not FMixerScrubbing and (FDurationSec > 0) and (InpEl('mixer-seek') <> nil) then
  begin
    if MixerLoopActive then
    begin
      InpEl('mixer-seek').value := IntToStr(Round(1000.0 * (LCur - FMixerFrom) / (FMixerTo - FMixerFrom)));
      InpEl('mixer-seek').setAttribute('aria-valuetext', FmtSecMs(LCur) + ' in loop ' +
        FmtSecMs(FMixerFrom) + ' to ' + FmtSecMs(FMixerTo));
    end
    else
    begin
      InpEl('mixer-seek').value := IntToStr(Round(1000.0 * LCur / TransportDuration));
      InpEl('mixer-seek').setAttribute('aria-valuetext', FmtSecMs(LCur) + ' of ' + FmtSecMs(TransportDuration));
    end;
    El('mixer-seek-time').textContent := FmtSecMs(LCur);
  end;
  LZoomX := FDurationSec / Max(0.2, FViewEndSec - FViewStartSec);
  if El('inp-zoom-readout') <> nil then
    El('inp-zoom-readout').textContent := FloatToStr(Round(LZoomX * 10.0) / 10.0) + 'x';

  if FBufferPending and (FData = nil) and (El('inp-clock-readout') <> nil) then
    El('inp-clock-readout').textContent := 'Loading score…';
  LPlayBtn := El('btn-inp-play');
  if LPlayBtn <> nil then
  begin
    TJSHTMLButtonElement(LPlayBtn).disabled := FBufferPending or
      ((not FHasStems) and (FMasterFallbackBuf = nil));
    SetCls(LPlayBtn, 'is-playing', FIsPlaying);
    if FIsPlaying then LPlayBtn.setAttribute('aria-label', 'Pause preview')
    else LPlayBtn.setAttribute('aria-label', 'Play preview');
    if LPlayBtn.getAttribute('data-playing') <> IfThen(FIsPlaying, '1', '0') then
    begin
      LPlayBtn.setAttribute('data-playing', IfThen(FIsPlaying, '1', '0'));
      LPlayBtn.innerHTML := IfThen(FIsPlaying,
        '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-pause"/></svg> Pause',
        '<svg class="ico ico-sm" aria-hidden="true"><use href="#ico-play"/></svg> Play');
    end;
  end;

  LAudioPill := El('inp-stem-status-pill');
  if LAudioPill <> nil then
  begin
    if FBufferPending then
      LAudioPill.textContent := 'Loading ' + IntToStr(FStemsLoadedCount) + '/6'
    else if FHasStems and (FStemsLoadedCount >= 6) then
      LAudioPill.textContent := '6 Live Stems Ready'
    else if FHasStems and (FStemsLoadedCount > 0) then
      LAudioPill.textContent := 'Stems ' + IntToStr(FStemsLoadedCount) + '/6…'
    else if FMasterFallbackBuf <> nil then
      LAudioPill.textContent := 'Master Audio Ready'
    else
      LAudioPill.textContent := 'Audio unavailable';
  end;
end;

procedure TStudioInpaintWorkbench.RenderTrackHeaders;
var
  LBox: TJSHTMLElement;
  I, LEditsCount, S: Integer;
  LRow: TJSHTMLElement;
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
        '<button type="button" class="inp-ms-btn' + IfThen(FTracks[I].Muted, ' is-mute', '') + '" data-m="' + IntToStr(I) + '" aria-label="Mute ' + EscH(FTracks[I].Name) + '" aria-pressed="' + IfThen(FTracks[I].Muted, 'true', 'false') + '" title="Mute ' + EscH(FTracks[I].Name) + '">M</button>' +
        '<button type="button" class="inp-ms-btn' + IfThen(FTracks[I].Solo, ' is-solo', '') + '" data-s="' + IntToStr(I) + '" aria-label="Solo ' + EscH(FTracks[I].Name) + '" aria-pressed="' + IfThen(FTracks[I].Solo, 'true', 'false') + '" title="Solo ' + EscH(FTracks[I].Name) + '">S</button>' +
        '<input type="range" class="inp-vol-slider" min="0" max="125" value="' + IntToStr(Round(FTracks[I].Gain * 100.0)) +
          '" data-g="' + IntToStr(I) + '" aria-valuetext="' + IntToStr(Round(FTracks[I].Gain * 100.0)) +
          ' percent" aria-label="' + EscH(FTracks[I].Name) + ' gain">' +
        '<span class="mixer-level" id="mixer-level-' + IntToStr(I) + '">' +
          IntToStr(Round(FTracks[I].Gain * 100.0)) + '%</span>' +
        '<button type="button" class="inp-paint-btn' + IfThen(FTracks[I].TargetPaint, ' active', '') + '" data-p="' + IntToStr(I) +
          '" title="Toggle WFC Guided Inpaint target on ' + EscH(FTracks[I].Name) + '">' +
          IfThen(FTracks[I].TargetPaint, 'Paint ON', 'Lock') +
        '</button>' +
      '</div>';

    if FBufferPending or not FHasStems then
    begin
      TJSHTMLButtonElement(LRow.querySelector('[data-m]')).disabled := True;
      TJSHTMLButtonElement(LRow.querySelector('[data-s]')).disabled := True;
      TJSHTMLInputElement(LRow.querySelector('[data-g]')).disabled := True;
    end;
    LBox.appendChild(LRow);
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
    FPendingParentJobId := FJobId;
    if InpEl('inp-seed') <> nil then InpEl('inp-seed').value := IntToStr(LSeed + 17);
    if Assigned(FOnJobSubmitted) then FOnJobSubmitted(FPendingJobId, JStr(LRespObj, 'request_sha256'));
    SetPanelStatus('Rendering a revision. Open it from Runs when ready.', False, True);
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
    FPendingParentJobId := ASourceJobId;
    if Assigned(FOnJobSubmitted) then FOnJobSubmitted(FPendingJobId, JStr(LRespObj, 'request_sha256'));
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
  I, S, LGen: Integer;
  LAnyStemBytes: Boolean;
begin
  if Trim(AJobId) = '' then Exit;
  if (not AForceReload) and (FJobId = AJobId) and (FData <> nil) and
     (FBufferPending or FHasStems or (FMasterFallbackBuf <> nil)) then
  begin
    RenderAll;
    if FVoxel <> nil then FVoxel.Render;
    Exit;
  end;

  PauseAudio;
  { Invalidate the previous job before waiting for the new history.
    A late decode or a failed fetch must never play the old take. }
  Inc(FAudioLoadGen);
  Inc(FWfcGraphReqSeq);
  Inc(FWfcEvalReqSeq);
  Inc(FWfcApplyReqSeq);
  Inc(FSeekSeq);
  FWfcGraph := nil;
  FWfcLastEval := nil;
  FWfcInspPassId := '';
  if El('wfc-soft-banner') <> nil then begin El('wfc-soft-banner').innerHTML := ''; El('wfc-soft-banner').setAttribute('hidden', 'hidden'); end;
  if El('wfc-conflict-box') <> nil then begin El('wfc-conflict-box').innerHTML := ''; El('wfc-conflict-box').setAttribute('hidden', 'hidden'); end;
  if El('wfc-edit-status') <> nil then El('wfc-edit-status').textContent := '';
  LGen := FAudioLoadGen;
  FBufferPending := True;
  ClearStemBuffers;
  RecallMixer;
  ResetMixer;
  RenderTrackHeaders;
  FData := nil;
  FJobId := AJobId;
  UpdateMixerRange;
  FLoading := True;
  UpdateTransportHud;
  FSelectedBlamePart := -1;
  FSelectedBlameSpanIdx := -1;
  SetPanelStatus('Loading multi-track score, 3D WFC voxel lattice & Edit History…', False, True);

  try
    LResp := await(TJSResponse, FFetch('/api/studio/inpaint-history?job=' + encodeURIComponent(AJobId), 'GET', ''));
    if FAudioLoadGen <> LGen then Exit;
    if not LResp.ok then
    begin
      SetPanelStatus('Could not load Guided Inpaint session (HTTP ' + IntToStr(LResp.status) + ').', True);
      FLoading := False;
      FBufferPending := False;
      FHasStems := False;
      UpdateTransportHud;
      SyncLevelComparison;
      Exit;
    end;
    LObj := TJSObject(await(JSValue, LResp.json));
    if FAudioLoadGen <> LGen then Exit;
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
    if FMixerView then FPlayOffsetSec := MixerPosition(Max(0.0, Min(FMixerStart, FDurationSec)))
    else FPlayOffsetSec := FSelStartSec;
    UpdateMixerRange;

    LAnyStemBytes := False;
    LParts := JArr(FData, 'parts');
    for I := 0 to 5 do
    begin
      FTracks[I].Patch := '';
      FTracks[I].WavBytes := 0;
      FTracks[I].TakeGain := 1.0;
      SetLength(FTracks[I].BlameSpans, 0);
      if (LParts <> nil) and (I < LParts.Length) and isObject(LParts[I]) then
      begin
        LPartObj := TJSObject(LParts[I]);
        FTracks[I].Patch := JStr(LPartObj, 'patch', '');
        FTracks[I].TakeGain := Max(0.0, Min(125.0, JNum(LPartObj, 'level', 100))) / 100;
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
    ResetMixer;
    SyncLevelComparison;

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
    RenderCompositionSections;
    RestoreWfcDraft;
    FWfcLastSyncedBar := -1;
    FWfcLastSyncedStep := -1;
    FWfcInspBar := Max(0, SecToBarIndex(FSelStartSec));
    FWfcInspStep := 0;
    if InpEl('wfc-insp-bar') <> nil then InpEl('wfc-insp-bar').value := IntToStr(FWfcInspBar + 1);
    if InpEl('wfc-insp-step') <> nil then InpEl('wfc-insp-step').value := '1';
    LoadWfcGraphSnapshot(FWfcInspBar, FWfcInspStep, FWfcInspRole);

    // Decode this take's stems and extract waveform peaks.
    LoadAllStemBuffers(AJobId, FAudioLoadGen);
    if FVisible then StartRaf;
  except
    on E: Exception do
    begin
      if FAudioLoadGen <> LGen then Exit;
      FLoading := False;
      FBufferPending := False;
      FHasStems := False;
      UpdateTransportHud;
      SyncLevelComparison;
      SetPanelStatus('Failed to load Guided Inpaint: ' + E.Message, True);
    end;
  end;
end;

procedure TStudioInpaintWorkbench.DockMixer;
var
  Dock, Keys, Rail, Pill, Target: TJSHTMLElement;
  UseDock: Boolean;
begin
  Dock := El('np-mixer');
  Keys := El('inp-transport');
  Rail := El('mixer-summary');
  Pill := El('inp-stem-status-pill');
  if (Dock = nil) or (Keys = nil) or (Rail = nil) or (Pill = nil) then Exit;
  UseDock := FVisible and FMixerView and not El('now-playing-dock').hasAttribute('hidden');
  if UseDock then
  begin
    if Keys.parentElement <> Dock then
    begin
      El('mixer-balance').appendChild(Pill);
      Dock.appendChild(Keys);
      Dock.appendChild(Rail);
    end;
    Dock.removeAttribute('hidden');
  end
  else
  begin
    if Keys.parentElement = Dock then
    begin
      Target := El('inp-toolbar');
      Target.insertBefore(Keys, Target.firstChild);
      Keys.appendChild(Pill);
      Target.parentElement.insertBefore(Rail, El('mixer-balance'));
    end;
    Dock.setAttribute('hidden', '');
  end;
end;

function TStudioInpaintWorkbench.MixerCue(const AJob: String): Double;
begin
  Result := -1;
  if FVisible and FMixerView and (FJobId = AJob) and (FData <> nil) and
     not FBufferPending then Result := CurrentPlaySec;
end;

function TStudioInpaintWorkbench.MixerKey: String;
var
  I: Integer;
begin
  Result := '';
  if (FJobId = '') or (JStr(FData, 'job_id') <> FJobId) or
     (Length(JStr(FData, 'plan_sha256')) <> 64) or
     (FStemsLoadedCount <> Length(FTracks)) or not FHasStems or FBufferPending then Exit;
  for I := 0 to High(FTracks) do
    if not FTracks[I].Loaded or (Length(FTracks[I].Tag) <> 66) or
       (Copy(FTracks[I].Tag, 1, 1) <> '"') or (Copy(FTracks[I].Tag, 66, 1) <> '"') then Exit;
  Result := 'pythian.studio.balance.v1.' + FJobId;
end;

function TStudioInpaintWorkbench.MixerSettings: TJSObject;
var
  I: Integer;
  Parts: TJSArray;
  Part: TJSObject;
begin
  Result := nil;
  if MixerKey = '' then Exit;
  Result := TJSObject.new;
  Result['job'] := FJobId;
  Result['plan'] := JStr(FData, 'plan_sha256');
  Parts := TJSArray.new;
  Result['parts'] := Parts;
  for I := 0 to High(FTracks) do
  begin
    Part := TJSObject.new;
    Part['tag'] := FTracks[I].Tag;
    Part['gain'] := Round(100 * FTracks[I].Gain);
    Part['mute'] := FTracks[I].Muted;
    Part['solo'] := FTracks[I].Solo;
    Parts.push(Part);
  end;
end;

function TStudioInpaintWorkbench.ApplyMixerSettings(const AState: TJSObject): Boolean;
var
  I: Integer;
  Parts: TJSArray;
  Part: TJSObject;
  Level: Double;
begin
  Result := False;
  if (MixerKey = '') or (AState = nil) or (JStr(AState, 'job') <> FJobId) or
     (JStr(AState, 'plan') <> JStr(FData, 'plan_sha256')) then Exit;
  Parts := JArr(AState, 'parts');
  if (Parts = nil) or (Parts.length <> Length(FTracks)) then Exit;
  { Reject the whole balance before applying even one fader. }
  for I := 0 to High(FTracks) do
  begin
    if not isObject(Parts[I]) then Exit;
    Part := TJSObject(Parts[I]);
    Level := JNum(Part, 'gain', -1);
    if (JStr(Part, 'tag') <> FTracks[I].Tag) or (Level < 0) or (Level > 125) or
       (Level <> Round(Level)) or not isBoolean(Part['mute']) or not isBoolean(Part['solo']) then Exit;
  end;
  for I := 0 to High(FTracks) do
  begin
    Part := TJSObject(Parts[I]);
    FTracks[I].Gain := JNum(Part, 'gain') / 100;
    FTracks[I].Muted := JBool(Part, 'mute');
    FTracks[I].Solo := JBool(Part, 'solo');
  end;
  FCompareLevels := False;
  Result := True;
end;

procedure TStudioInpaintWorkbench.RecallMixer;
var
  Toggle: TJSHTMLInputElement;
  Saved: String;
  State: JSValue;
begin
  Toggle := InpEl('mixer-remember');
  if Toggle = nil then Exit;
  Toggle.checked := False;
  Toggle.disabled := MixerKey = '';
  if Toggle.disabled then Exit;
  try
    State := window.localStorage.getItem(MixerKey);
  except
    { A browser can deny storage. Faders remain available for this session. }
    Toggle.disabled := True;
    Exit;
  end;
  { Web Storage returns null on first use, even though the RTL declares String. }
  if not isString(State) then Exit;
  Saved := String(State);
  if (Saved = '') or (Length(Saved) > 8192) then Exit;
  try
    State := TJSJSON.parse(Saved);
    if isObject(State) and ApplyMixerSettings(TJSObject(State)) then
      Toggle.checked := True;
  except
    { A malformed balance must not disable a later explicit save. }
    Exit;
  end;
end;

procedure TStudioInpaintWorkbench.RememberMixer(const AExplicit: Boolean);
var
  Toggle: TJSHTMLInputElement;
  Key: String;
begin
  if not FMixerView then Exit;
  Toggle := InpEl('mixer-remember');
  if (Toggle = nil) or Toggle.disabled or (not Toggle.checked and not AExplicit) then Exit;
  Key := MixerKey;
  if Key = '' then Exit;
  try
    if Toggle.checked then window.localStorage.setItem(Key, TJSJSON.stringify(MixerSettings))
    else window.localStorage.removeItem(Key);
  except
    Toggle.checked := False;
    if Assigned(FOnToast) then FOnToast('This browser could not update the saved balance.', True);
  end;
end;

procedure TStudioInpaintWorkbench.ResetMixer;
var
  I: Integer;
begin
  for I := 0 to High(FTracks) do
  begin
    FTracks[I].Muted := False;
    FTracks[I].Solo := False;
    FTracks[I].Gain := FTracks[I].TakeGain;
  end;
  FCompareLevels := False;
end;

function TStudioInpaintWorkbench.PlayingMixerTime(const AJobId: String): Double;
begin
  Result := -1;
  if FMixerView and FVisible and FIsPlaying and (FJobId = AJobId) then
    Result := CurrentPlaySec;
end;

procedure TStudioInpaintWorkbench.FollowPlayingTake;
begin
  if FMixerView then FMixerFollow := True;
end;

function TStudioInpaintWorkbench.TransportDuration: Double;
begin
  { The score ends at the last written bar. Released strings, effects and
    percussion can still be audible afterwards in every rendered part. }
  if FMixerView and (FDecodedDuration > 0) then Result := FDecodedDuration
  else Result := FDurationSec;
end;

function TStudioInpaintWorkbench.MixerLoopActive: Boolean;
begin
  Result := FMixerView and (FMixerLoopJob <> '') and (FMixerLoopJob = FJobId) and
    (FMixerFrom >= 0) and (FMixerTo > FMixerFrom) and (FMixerTo <= TransportDuration + 0.5 / FSampleRate);
end;

function TStudioInpaintWorkbench.MixerPosition(const ASec: Double): Double;
begin
  Result := ASec;
  if MixerLoopActive and ((ASec < FMixerFrom) or (ASec >= FMixerTo)) then
    Result := FMixerFrom;
end;

function TStudioInpaintWorkbench.MixerSeekTime: Double;
var
  LF: Double;
begin
  LF := StrToIntDef(InpEl('mixer-seek').value, 0) / 1000.0;
  if MixerLoopActive then
    Result := Min(FMixerTo - 1.0 / FSampleRate, FMixerFrom + (FMixerTo - FMixerFrom) * LF)
  else Result := TransportDuration * LF;
end;

procedure TStudioInpaintWorkbench.UpdateMixerRange;
var
  LEl: TJSElement;
begin
  LEl := El('mixer-loop');
  if LEl = nil then Exit;
  if MixerLoopActive then
  begin
    El('mixer-loop-range').textContent := 'Loop ' + FmtSecMs(FMixerFrom) + ' – ' + FmtSecMs(FMixerTo);
    LEl.removeAttribute('hidden');
  end
  else LEl.setAttribute('hidden', 'hidden');
end;

procedure TStudioInpaintWorkbench.SetMixerLoop(const AJobId: String; const AStart, AStop: Double);
var
  LResume: Boolean;
begin
  if (FMixerLoopJob = AJobId) and (FMixerFrom = AStart) and (FMixerTo = AStop) then Exit;
  LResume := FMixerView and FIsPlaying and (MixerLoopActive or
    ((FJobId = AJobId) and (AStart >= 0) and (AStop > AStart) and (AStop <= TransportDuration + 0.5 / FSampleRate)));
  if LResume then StopAudioSources(True);
  FMixerLoopJob := AJobId;
  FMixerFrom := AStart;
  FMixerTo := AStop;
  if not FMixerView then Exit;
  FPlayOffsetSec := MixerPosition(FPlayOffsetSec);
  FMixerScrubbing := False;
  UpdateMixerRange;
  if LResume and (AJobId = FJobId) then StartPlaybackFrom(FPlayOffsetSec)
  else UpdateTransportHud;
end;

procedure TStudioInpaintWorkbench.SetMixerView(const AMixer: Boolean; const AStart: Double);
begin
  if FMixerView <> AMixer then PauseAudio;
  FMixerView := AMixer;
  if not AMixer then FPlayOffsetSec := Min(FPlayOffsetSec, FDurationSec);
  DockMixer;
  SyncLevelComparison;
  FMixerFollow := AMixer;
  FMixerScrubbing := False;
  FMixerStart := AStart;
  if AMixer and not FIsPlaying then
  begin
    if AStart >= 0 then FPlayOffsetSec := Min(AStart, TransportDuration);
    FPlayOffsetSec := MixerPosition(FPlayOffsetSec);
  end;
  UpdateMixerRange;
  SetCls(El('stage-xray-panel'), 'is-mixer', AMixer);
  UpdateTransportHud;
  FNeedsRedraw := True;
end;

procedure TStudioInpaintWorkbench.SetVisible(const AVisible: Boolean);
begin
  FVisible := AVisible;
  DockMixer;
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

procedure TStudioInpaintWorkbench.NotifyRevisionFinished(const AJobId: String; const AReady: Boolean);
var
  LTa: TJSHTMLTextAreaElement;
  LRec: TWfcSubmissionRec;
  LStoredScript: String;
  LStoredRev: Integer;
  LHasNewerDraft, LViewingParent, LStoredCleared, LWasCleared: Boolean;
begin
  if TakeWfcSubmission(AJobId, LRec) then
  begin
    LViewingParent := (FJobId = LRec.ParentJobId) and (JStr(FData, 'plan_sha256', '') = LRec.PlanSha);
    if (not AReady) and (LRec.ScriptText <> '') then
    begin
      LHasNewerDraft := False;
      LWasCleared := False;
      if ReadWfcDraftFor(LRec.ParentJobId, LRec.PlanSha, LStoredScript, LStoredRev, LStoredCleared) then
      begin
        if LStoredCleared and (LStoredRev > LRec.DraftRevAtSubmit) then
        begin
          LHasNewerDraft := True;
          LWasCleared := True;
        end
        else if (not LStoredCleared) and
                ((LStoredRev > LRec.DraftRevAtSubmit) or
                 ((Trim(LStoredScript) <> '') and (Trim(LStoredScript) <> Trim(LRec.ScriptText)))) then
          LHasNewerDraft := True;
      end;
      LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
      if LViewingParent and (LTa <> nil) and (Trim(LTa.value) <> '') and
         (Trim(LTa.value) <> Trim(LRec.ScriptText)) then
      begin
        LHasNewerDraft := True;
        LWasCleared := False;
      end;

      if not LHasNewerDraft then
      begin
        SaveWfcDraftFor(LRec.ParentJobId, LRec.PlanSha, LRec.ScriptText, LRec.DraftRevAtSubmit);
        if LViewingParent and (LTa <> nil) and (Trim(LTa.value) = '') then
          LTa.value := LRec.ScriptText;
        if LViewingParent and (El('wfc-edit-status') <> nil) then
          El('wfc-edit-status').textContent :=
            'WFC edit ' + AJobId + ' failed — your script draft was preserved so you can adjust and retry.';
      end
      else if LViewingParent and (El('wfc-edit-status') <> nil) then
      begin
        if LWasCleared then
          El('wfc-edit-status').textContent :=
            'WFC edit ' + AJobId + ' failed — kept your cleared draft.'
        else
          El('wfc-edit-status').textContent :=
            'WFC edit ' + AJobId + ' failed — kept your newer unsent draft edits.';
      end;
    end;
  end;
  if (FPendingJobId = '') or (AJobId <> FPendingJobId) then Exit;
  LViewingParent := (FPendingParentJobId = '') or (FJobId = FPendingParentJobId);
  FPendingJobId := '';
  FPendingParentJobId := '';
  if LViewingParent then
  begin
    if AReady then SetPanelStatus('Revision ready. Open it from Runs to compare.', False, False)
    else SetPanelStatus('Revision unavailable. Check Runs for details.', True, False);
  end;
end;

type
  TWfcClickProc = reference to procedure(AE: TJSEvent);

procedure AddWfcClick(const AEl: TJSEventTarget; const AFn: TWfcClickProc);
begin
  if AEl <> nil then AEl.addEventListener('click', JSValue(AFn));
end;

function HumanizeSectionTitle(const ASecId: String; const AIsRet, APlanEnd: Boolean;
  const AB0, AB1: Integer): String;
var
  LLow, LKind: String;
begin
  LLow := LowerCase(Trim(ASecId));
  if APlanEnd or (Pos('outro', LLow) > 0) or (Pos('resolve', LLow) > 0) then LKind := 'Outro'
  else if AIsRet or (Pos('return', LLow) > 0) then LKind := 'Return'
  else if Pos('intro', LLow) > 0 then LKind := 'Intro'
  else if Pos('chorus', LLow) > 0 then LKind := 'Chorus'
  else if Pos('peak', LLow) > 0 then LKind := 'Peak'
  else if Pos('drop', LLow) > 0 then LKind := 'Drop'
  else if Pos('bridge', LLow) > 0 then LKind := 'Bridge'
  else if Pos('verse', LLow) > 0 then LKind := 'Verse'
  else if Pos('build', LLow) > 0 then LKind := 'Build'
  else LKind := 'Section';
  Result := LKind + ' · Bars ' + IntToStr(AB0 + 1) + '–' + IntToStr(AB1 + 1);
end;

procedure TStudioInpaintWorkbench.RenderCompositionSections;
var
  LCard, LStrip, LBadge, LKinBadge: TJSHTMLElement;
  LSecs, LEntr: TJSArray;
  LSec, LKin: TJSObject;
  LBtn: TJSHTMLButtonElement;
  I, LB0, LB1, LExact, LOct, LTrans, LBestPct, LMeanPct, LCovPct, LBestB0, LBestB1, LBestMot: Integer;
  LSecId, LHumanTitle, LDev, LCad, LTransOut, LMeta, LBestSpan: String;
  LIsRet, LPlanEnd: Boolean;
  LTens: Double;
begin
  LCard := El('inpaint-sections-card');
  LStrip := El('inpaint-sections-strip');
  LBadge := El('inpaint-sections-badge');
  LKinBadge := El('inpaint-hook-kinship-badge');
  if (LCard = nil) or (LStrip = nil) then Exit;
  LStrip.innerHTML := '';
  if LKinBadge <> nil then
  begin
    LKin := JObj(FData, 'hook_kinship');
    if (LKin <> nil) and (Trunc(JNum(LKin, 'generated_phrase_count', 0)) > 0) then
    begin
      LExact := Trunc(JNum(LKin, 'exact_copy_count', 0));
      LOct := Trunc(JNum(LKin, 'octave_copy_count', 0));
      LTrans := Trunc(JNum(LKin, 'transposed_copy_count', 0));
      LBestPct := Round(JNum(LKin, 'best_kinship_01', 0.0) * 100.0);
      LMeanPct := Round(JNum(LKin, 'mean_kinship_01', 0.0) * 100.0);
      LCovPct := Round(JNum(LKin, 'coverage_01', 0.0) * 100.0);
      LBestB0 := Trunc(JNum(LKin, 'best_phrase_bar_start', -1));
      LBestB1 := Trunc(JNum(LKin, 'best_phrase_bar_end', -1));
      LBestMot := Trunc(JNum(LKin, 'best_source_motif', -1));
      if (LBestB0 >= 0) and (LBestB1 >= LBestB0) then
        LBestSpan := ' (bars ' + IntToStr(LBestB0 + 1) + '–' + IntToStr(LBestB1 + 1) +
          IfThen(LBestMot >= 0, ' vs motif #' + IntToStr(LBestMot), '') + ')'
      else
        LBestSpan := '';
      LKinBadge.textContent := 'Best phrase ' + IntToStr(LBestPct) + '%' + LBestSpan +
        ' · Mean ' + IntToStr(LMeanPct) + '% · Cov ' + IntToStr(LCovPct) + '%' +
        ' · Exact ' + IntToStr(LExact) + ' / Oct ' + IntToStr(LOct) + ' / Trans ' + IntToStr(LTrans);
      SetCls(LKinBadge, 'is-warning', (LExact + LOct + LTrans) > 0);
      LKinBadge.removeAttribute('hidden');
    end
    else
      LKinBadge.setAttribute('hidden', 'hidden');
  end;
  LSecs := JArr(FData, 'composition_sections');
  if (LSecs = nil) or (LSecs.Length = 0) then
  begin
    LCard.setAttribute('hidden', 'hidden');
    Exit;
  end;
  LCard.removeAttribute('hidden');
  if LBadge <> nil then LBadge.textContent := IntToStr(LSecs.Length) + ' sections';
  for I := 0 to LSecs.Length - 1 do
  begin
    LSec := TJSObject(LSecs[I]);
    if LSec = nil then Continue;
    LSecId := JStr(LSec, 'section_id', 'sec_' + IntToStr(I + 1));
    LB0 := Trunc(JNum(LSec, 'start_bar', 0));
    LB1 := Max(LB0, Trunc(JNum(LSec, 'end_bar', LB0)));
    LDev := JStr(LSec, 'motif_development', '');
    LCad := JStr(LSec, 'cadence_summary', JStr(LSec, 'cadence', ''));
    LTransOut := JStr(LSec, 'transition_out', '');
    LIsRet := JBool(LSec, 'has_hook_return', JBool(LSec, 'is_return', False));
    LPlanEnd := JBool(LSec, 'planned_ending', False);
    LTens := JNum(LSec, 'tension_01', -1.0);
    LEntr := JArr(LSec, 'entrances');

    LHumanTitle := HumanizeSectionTitle(LSecId, LIsRet, LPlanEnd, LB0, LB1);
    LMeta := LSecId;
    if LDev <> '' then LMeta := LMeta + ' · ' + LDev;
    if LTens >= 0.0 then LMeta := LMeta + ' · T=' + IntToStr(Round(LTens * 100.0)) + '%';
    if (LEntr <> nil) and (LEntr.Length > 0) then
      LMeta := LMeta + ' · ' + IntToStr(LEntr.Length) + ' parts';
    if LPlanEnd then LMeta := LMeta + ' · planned ending'
    else if (LTransOut <> '') and (LTransOut <> 'continue') then
      LMeta := LMeta + ' · ' + LTransOut;
    if LCad <> '' then LMeta := LMeta + ' · ' + LCad;

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'm5-sec-pill';
    LBtn.setAttribute('data-bar0', IntToStr(LB0));
    LBtn.setAttribute('data-bar1', IntToStr(LB1));
    LBtn.setAttribute('data-sec-id', LSecId);
    LBtn.innerHTML := '<strong>' + EscH(LHumanTitle) + '</strong><small>' + EscH(LMeta) + '</small>';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    var
      LEl: TJSElement;
      LS0, LS1: Integer;
    begin
      LEl := TJSElement(AE.currentTarget);
      LS0 := StrToIntDef(LEl.getAttribute('data-bar0'), 0);
      LS1 := StrToIntDef(LEl.getAttribute('data-bar1'), LS0);
      FSelStartSec := BarStartSec(LS0);
      FSelEndSec := BarEndSec(LS1);
      SeekToSec(FSelStartSec, FIsPlaying);
      SyncVoxelState;
      RenderSelectionSummary;
      FNeedsRedraw := True;
      SyncWfcToTransportSec(FSelStartSec, True);
    end);
    LStrip.appendChild(LBtn);
  end;
end;

procedure TStudioInpaintWorkbench.SyncWfcToTransportSec(const ASec: Double; const AForce: Boolean);
var
  LBar, LStep, I, LB0, LB1: Integer;
  LBStart, LBEnd: Double;
  LPills: TJSNodeList;
  LPill: TJSElement;
begin
  if (FJobId = '') or (FData = nil) then Exit;
  LBar := Max(0, SecToBarIndex(ASec));
  LBStart := BarStartSec(LBar);
  LBEnd := BarEndSec(LBar);
  LStep := Max(0, Min(7, Floor(((ASec - LBStart) / Max(0.05, LBEnd - LBStart)) * 8.0)));

  { Highlight the active composition section matching current transport bar }
  LPills := document.querySelectorAll('#inpaint-sections-strip .m5-sec-pill');
  if LPills <> nil then
    for I := 0 to LPills.length - 1 do
    begin
      LPill := TJSElement(LPills[I]);
      LB0 := StrToIntDef(LPill.getAttribute('data-bar0'), -1);
      LB1 := StrToIntDef(LPill.getAttribute('data-bar1'), -1);
      SetCls(TJSHTMLElement(LPill), 'active', (LBar >= LB0) and (LBar <= LB1));
    end;

  if (not FWfcFollowTransport) and (not AForce) then Exit;
  if (not AForce) and (LBar = FWfcLastSyncedBar) and (LStep = FWfcLastSyncedStep) then Exit;
  FWfcLastSyncedBar := LBar;
  FWfcLastSyncedStep := LStep;
  if InpEl('wfc-insp-bar') <> nil then InpEl('wfc-insp-bar').value := IntToStr(LBar + 1);
  if InpEl('wfc-insp-step') <> nil then InpEl('wfc-insp-step').value := IntToStr(LStep + 1);
  LoadWfcGraphSnapshot(LBar, LStep, FWfcInspRole, FWfcInspPassId);
end;

procedure TStudioInpaintWorkbench.LoadWfcGraphSnapshot(const ABar, AStep: Integer;
  const ARole: String; const APassId: String);
var
  LCell, LReqSeq: Integer;
  LUrl, LRole, LPassId, LReqJob: String;
  LResp: TJSResponse;
  LObj: TJSObject;
begin
  if (FJobId = '') or (not Assigned(FFetch)) then Exit;
  LRole := Trim(ARole);
  if LRole = '' then LRole := 'lead';
  LPassId := Trim(APassId);
  FWfcInspRole := LRole;
  FWfcInspPassId := LPassId;
  FWfcInspBar := Max(0, ABar);
  FWfcInspStep := Max(0, Min(7, AStep));
  Inc(FWfcGraphReqSeq);
  LReqSeq := FWfcGraphReqSeq;
  LReqJob := FJobId;
  LCell := FWfcInspBar * 8 + FWfcInspStep;
  LUrl := '/api/studio/wfc-graph?job=' + encodeURIComponent(LReqJob) +
    '&cell=' + IntToStr(LCell) + '&role=' + encodeURIComponent(LRole);
  if LPassId <> '' then
    LUrl := LUrl + '&pass=' + encodeURIComponent(LPassId);
  try
    LResp := await(TJSResponse, FFetch(LUrl, 'GET', ''));
    if (LReqSeq <> FWfcGraphReqSeq) or (FJobId <> LReqJob) then Exit;
    if not LResp.ok then
    begin
      if El('wfc-insp-badge') <> nil then
        El('wfc-insp-badge').textContent := 'Graph unavailable';
      Exit;
    end;
    LObj := TJSObject(await(JSValue, LResp.json));
    if (LReqSeq <> FWfcGraphReqSeq) or (FJobId <> LReqJob) then Exit;
    FWfcGraph := LObj;
    if JStr(FWfcGraph, 'selected_pass_id', '') <> '' then
      FWfcInspPassId := JStr(FWfcGraph, 'selected_pass_id', '');
    RenderWfcGraphInspector;
  except
    on E: Exception do
    begin
      if (LReqSeq <> FWfcGraphReqSeq) or (FJobId <> LReqJob) then Exit;
      if El('wfc-insp-badge') <> nil then
        El('wfc-insp-badge').textContent := 'Error: ' + E.Message;
    end;
  end;
end;

procedure TStudioInpaintWorkbench.RenderWfcGraphInspector;
var
  LPasses, LAlts, LPerf, LDeps: TJSArray;
  LPass, LSel, LAlt, LNote: TJSObject;
  LStrip, LAltsEl, LPerfEl: TJSHTMLElement;
  LBtn: TJSHTMLButtonElement;
  I, J, LVocab, LStates, LBeforeCnt, LAfterCnt, LCellIdx, LBarIdx: Integer;
  LPName, LPRole, LPassId, LActivePassId, LPDim, LPOrig, LDepStr, LChosen, LChosenH, LTok, LHum, LPart, LAct: String;
  LDomSrc, LSeamWarn, LNotesText: String;
  LPitches: TJSArray;
begin
  if FWfcGraph = nil then Exit;
  LActivePassId := JStr(FWfcGraph, 'selected_pass_id', FWfcInspPassId);
  if El('wfc-insp-origin') <> nil then
    El('wfc-insp-origin').textContent := JStr(FWfcGraph, 'origin_kind', 'measured');
  if El('wfc-insp-badge') <> nil then
    El('wfc-insp-badge').textContent := IntToStr(Trunc(JNum(FWfcGraph, 'total_bars', 0))) + ' bars · ' +
      IntToStr(Trunc(JNum(FWfcGraph, 'total_cells', 0))) + ' cells · ' +
      IntToStr(Trunc(JNum(FWfcGraph, 'tempo_bpm', 100))) + ' BPM';

  LStrip := El('wfc-passes-strip');
  if LStrip <> nil then
  begin
    LStrip.innerHTML := '';
    LPasses := JArr(FWfcGraph, 'passes');
    if LPasses <> nil then
      for I := 0 to LPasses.Length - 1 do
      begin
        LPass := TJSObject(LPasses[I]);
        LPName := JStr(LPass, 'name', '');
        LPRole := JStr(LPass, 'role', '');
        LPassId := JStr(LPass, 'pass_id', JStr(LPass, 'provider_key', ''));
        LPDim := JStr(LPass, 'dimension', '');
        LPOrig := JStr(LPass, 'origin', 'measured');
        LVocab := Trunc(JNum(LPass, 'vocabulary_size', 0));
        LStates := Trunc(JNum(LPass, 'state_count', 0));
        LDepStr := '';
        LDeps := JArr(LPass, 'dependencies');
        if (LDeps <> nil) and (LDeps.Length > 0) then
        begin
          for J := 0 to LDeps.Length - 1 do
          begin
            if J > 0 then LDepStr := LDepStr + ', ';
            LDepStr := LDepStr + String(LDeps[J]);
          end;
          LDepStr := 'deps: ' + LDepStr;
        end
        else
          LDepStr := 'root pass';

        LBtn := TJSHTMLButtonElement(document.createElement('button'));
        LBtn.setAttribute('type', 'button');
        if LActivePassId <> '' then
          LBtn.className := 'm5-pass-chip' + IfThen(LowerCase(LPassId) = LowerCase(LActivePassId), ' active', '')
        else
          LBtn.className := 'm5-pass-chip' + IfThen(LowerCase(LPRole) = LowerCase(FWfcInspRole), ' active', '');
        LBtn.setAttribute('data-role', LPRole);
        LBtn.setAttribute('data-pass-id', LPassId);
        if JBool(LPass, 'state_count_recorded', True) then
          LBtn.innerHTML := '<strong>' + EscH(LPName) + '</strong>' +
            '<small>' + EscH(LPDim + ' · V=' + IntToStr(LVocab) + ' · S=' + IntToStr(LStates) + ' · ' + LPOrig) + '</small>' +
            '<small>' + EscH(LDepStr) + '</small>'
        else if Trunc(JNum(LPass, 'bar_count', 0)) > 0 then
          LBtn.innerHTML := '<strong>' + EscH(LPName) + '</strong>' +
            '<small>' + EscH(LPDim + ' · V=' + IntToStr(LVocab) + ' · Bars=' + IntToStr(Trunc(JNum(LPass, 'bar_count', 0))) + ' · ' + LPOrig) + '</small>' +
            '<small>' + EscH(LDepStr) + '</small>'
        else
          LBtn.innerHTML := '<strong>' + EscH(LPName) + '</strong>' +
            '<small>' + EscH(LPDim + ' · V=' + IntToStr(LVocab) + ' · Phrases=' + IntToStr(Trunc(JNum(LPass, 'phrase_count', 0))) + ' · ' + LPOrig) + '</small>' +
            '<small>' + EscH(LDepStr) + '</small>';
        if (LPassId <> '') or (LPRole <> '') then
          AddWfcClick(LBtn, procedure(AE: TJSEvent)
          var LR, LPid: String;
          begin
            LR := TJSElement(AE.currentTarget).getAttribute('data-role');
            LPid := TJSElement(AE.currentTarget).getAttribute('data-pass-id');
            if (SelEl('wfc-insp-role') <> nil) and (LR <> '') and (LR <> 'form') then
              SelEl('wfc-insp-role').value := LR;
            LoadWfcGraphSnapshot(FWfcInspBar, FWfcInspStep, LR, LPid);
          end);
        LStrip.appendChild(LBtn);
      end;
  end;

  LSel := JObj(FWfcGraph, 'selected_cell');
  if LSel = nil then Exit;
  LCellIdx := Trunc(JNum(LSel, 'cell_index', 0));
  LBarIdx := Trunc(JNum(LSel, 'bar_index', 0));
  LBeforeCnt := Trunc(JNum(LSel, 'domain_before_count', 0));
  LAfterCnt := Trunc(JNum(LSel, 'domain_after_count', 0));
  LChosen := JStr(LSel, 'chosen_token', '');
  LChosenH := JStr(LSel, 'chosen_human', LChosen);
  LDomSrc := JStr(LSel, 'domain_source', 'inferred_neighbor_seam');
  if JBool(LSel, 'has_seam_contradiction', False) then
    LSeamWarn := ' · <strong class="is-warning">Seam contradiction (0 compatible states)</strong>'
  else
    LSeamWarn := '';

  if El('wfc-cell-title') <> nil then
    El('wfc-cell-title').textContent := JStr(LSel, 'pass_name', FWfcInspRole) +
      ' · Bar ' + IntToStr(LBarIdx + 1) + ' Step ' + IntToStr(Trunc(JNum(LSel, 'step_in_bar', 0)) + 1) +
      ' (Cell ' + IntToStr(LCellIdx) + ')';
  if El('wfc-cell-counts') <> nil then
  begin
    if LDomSrc = 'unrecorded' then
      El('wfc-cell-counts').textContent := 'Domain Unrecorded · Catalog ' + IntToStr(Trunc(JNum(LSel, 'catalog_size', 0)))
    else
      El('wfc-cell-counts').textContent := 'Before ' + IntToStr(LBeforeCnt) + ' · After ' + IntToStr(LAfterCnt);
  end;
  if El('wfc-cell-meta') <> nil then
    El('wfc-cell-meta').innerHTML :=
      'Chosen (' + EscH(JStr(LSel, 'choice_source', 'recorded_collapse')) + '): <strong>' + EscH(LChosenH) + '</strong> <code>' + EscH(LChosen) + '</code> · ' +
      'States: <code>' + IntToStr(Trunc(JNum(LSel, 'prev_state_index', -1))) + ' → ' +
      IntToStr(Trunc(JNum(LSel, 'chosen_state_index', -1))) + ' → ' +
      IntToStr(Trunc(JNum(LSel, 'next_state_index', -1))) + '</code> · ' +
      'Domain: <code>' + EscH(LDomSrc) + '</code>' + LSeamWarn + ' · ' +
      'Time: ' + Format('%.2f', [JNum(LSel, 'cell_start_sec', 0)]) + 's · Origin: <strong>' +
      EscH(JStr(LSel, 'origin', 'measured')) + '</strong>';

  LAltsEl := El('wfc-alternatives-list');
  if LAltsEl <> nil then
  begin
    LAltsEl.innerHTML := '';
    if LDomSrc = 'unrecorded' then
    begin
      LAltsEl.innerHTML := '<span class="muted">Per-cell solver domain before/after was not recorded for this layer. Recorded winner is shown above; catalog preview (not solved legal alternatives):</span> ';
      LAlts := JArr(LSel, 'catalog_preview');
      if (LAlts <> nil) and (LAlts.Length > 0) then
        for I := 0 to Min(23, LAlts.Length - 1) do
        begin
          LAlt := TJSObject(LAlts[I]);
          LTok := JStr(LAlt, 'token', '');
          LHum := JStr(LAlt, 'human', LTok);
          LBtn := TJSHTMLButtonElement(document.createElement('button'));
          LBtn.setAttribute('type', 'button');
          LBtn.className := 'm5-alt-chip' + IfThen(JBool(LAlt, 'is_chosen', False), ' active', '');
          LBtn.disabled := True;
          LBtn.title := 'Style catalog preview entry (solver per-cell domain unrecorded)';
          LBtn.textContent := LHum + IfThen(JBool(LAlt, 'is_chosen', False), ' (chosen)', '');
          LAltsEl.appendChild(LBtn);
        end;
    end
    else
    begin
      LAlts := JArr(LSel, 'valid_alternatives');
      if (LAlts = nil) or (LAlts.Length = 0) then
        LAltsEl.innerHTML := '<span class="muted">No other seam-compatible alternatives at this single cell (try inspecting a neighbor cell or editing a multi-bar span).</span>'
      else
        for I := 0 to Min(23, LAlts.Length - 1) do
        begin
          LAlt := TJSObject(LAlts[I]);
          LTok := JStr(LAlt, 'token', '');
          LHum := JStr(LAlt, 'human', LTok);
          LBtn := TJSHTMLButtonElement(document.createElement('button'));
          LBtn.setAttribute('type', 'button');
          LBtn.className := 'm5-alt-chip';
          LBtn.title := 'Click to insert prefer directive for this legal WFC token (Shift+Click to lock)';
          LBtn.setAttribute('data-tok', LTok);
          LBtn.setAttribute('data-cell', IntToStr(LCellIdx));
          LBtn.textContent := LHum + ' (w=' + IntToStr(Trunc(JNum(LAlt, 'weight', 1))) + ')';
          AddWfcClick(LBtn, procedure(AE: TJSEvent)
          var
            LT, LMode, LLine, LCur: String;
            LC: Integer;
            LTa: TJSHTMLTextAreaElement;
          begin
            LT := TJSElement(AE.currentTarget).getAttribute('data-tok');
            LC := StrToIntDef(TJSElement(AE.currentTarget).getAttribute('data-cell'), 0);
            if TJSMouseEvent(AE).shiftKey then LMode := 'lock' else LMode := 'prefer';
            LLine := LMode + ' ' + FWfcInspRole + ' cells ' + IntToStr(LC) + '..' + IntToStr(LC) +
              ' tokens ' + LT + ' label "' + LMode + '_cell_' + IntToStr(LC) + '";';
            LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
            if LTa <> nil then
            begin
              LCur := Trim(LTa.value);
              if LCur <> '' then LTa.value := LCur + #10 + LLine
              else LTa.value := LLine;
              SaveWfcDraft;
            end;
          end);
          LAltsEl.appendChild(LBtn);
        end;
    end;
  end;

  LPerfEl := El('wfc-performed-notes');
  if LPerfEl <> nil then
  begin
    LPerf := JArr(LSel, 'performed_notes');
    if (LPerf = nil) or (LPerf.Length = 0) then
      LPerfEl.textContent := 'No performed attacks/holds recorded inside this cell.'
    else
    begin
      LNotesText := '';
      for I := 0 to Min(11, LPerf.Length - 1) do
      begin
        LNote := TJSObject(LPerf[I]);
        LPart := JStr(LNote, 'part', '');
        LAct := JStr(LNote, 'action', '');
        LPitches := JArr(LNote, 'pitches');
        if I > 0 then LNotesText := LNotesText + ' · ';
        LNotesText := LNotesText + LPart + ':' + LAct;
        if (LPitches <> nil) and (LPitches.Length > 0) then
        begin
          LNotesText := LNotesText + '[';
          for J := 0 to LPitches.Length - 1 do
          begin
            if J > 0 then LNotesText := LNotesText + ',';
            LNotesText := LNotesText + IntToStr(Trunc(Double(LPitches[J])));
          end;
          LNotesText := LNotesText + ']';
        end;
      end;
      LPerfEl.textContent := LNotesText;
    end;
  end;
  RenderWfcBridgesPanel;
end;

procedure TStudioInpaintWorkbench.AuditionBridgeWindow(const AStartSec, AEndSec: Double);
var
  LS, LE: Double;
begin
  LS := Max(0.0, AStartSec);
  LE := Max(LS + 0.25, AEndSec);
  FSelStartSec := LS;
  FSelEndSec := LE;
  RenderSelectionSummary;
  RenderTracksCanvas;
  StartPlaybackFrom(LS);
  if Assigned(FOnToast) then
    FOnToast('Auditioning ' + FmtSecMs(LS) + ' – ' + FmtSecMs(LE), False);
end;

procedure TStudioInpaintWorkbench.InsertBridgeDirective(const ALine: String;
  const AAutoEvaluate: Boolean);
var
  LTa: TJSHTMLTextAreaElement;
  LCur: String;
begin
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa = nil then Exit;
  LCur := Trim(LTa.value);
  if (LCur <> '') and (Pos(ALine, LCur) = 0) then
    LTa.value := LCur + #10 + ALine
  else if LCur = '' then
    LTa.value := ALine;
  SaveWfcDraft;
  if AAutoEvaluate then
    EvaluateWfcDirections;
end;

procedure TStudioInpaintWorkbench.KeepBridgeDiscovery(const ABr: TJSObject);
var
  LPhrIdx: Integer;
  LRelId, LSrcSpan, LDefaultName, LName, LErrTxt: String;
  LBody, LKeepItem, LSavedObj: TJSObject;
  LKeepArr: TJSArray;
  LResp: TJSResponse;
begin
  if (FJobId = '') or (ABr = nil) or (not Assigned(FFetch)) then Exit;
  LPhrIdx := Trunc(JNum(ABr, 'phrase_index', 0));
  LRelId := JStr(ABr, 'relation_id', '');
  LSrcSpan := JStr(ABr, 'source_span', '');
  LDefaultName := 'Kept Discovery · Phrase ' + IntToStr(LPhrIdx + 1);
  LName := Trim(window.prompt(
    'Save this musical relationship discovery as a new child style (parents remain immutable; playback and ratings never modify styles):',
    LDefaultName));
  if LName = '' then Exit;

  LKeepItem := TJSObject.new;
  LKeepItem['kind'] := 'answer_return';
  LKeepItem['relation_id'] := LRelId;
  LKeepItem['role'] := 'lead';
  LKeepItem['phrase_index'] := -1;
  LKeepItem['weight'] := 6;
  LKeepItem['locked'] := False;
  LKeepItem['source_span'] := LSrcSpan;
  LKeepItem['label'] := 'kept_discovery_p' + IntToStr(LPhrIdx);

  LKeepArr := TJSArray.new;
  LKeepArr.push(LKeepItem);

  LBody := TJSObject.new;
  LBody['format'] := 'pythian.studio.style.write.v1';
  LBody['job_id'] := FJobId;
  LBody['name'] := LName;
  LBody['keep_relationships'] := LKeepArr;

  try
    LResp := await(TJSResponse, FFetch('/api/studio/style', 'POST', TJSJSON.stringify(LBody)));
    if not LResp.ok then
    begin
      LErrTxt := Trim(String(await(JSValue, LResp.text)));
      if Assigned(FOnToast) then
        FOnToast('Keep Discovery failed: ' + LErrTxt, True);
      Exit;
    end;
    LSavedObj := TJSObject(await(JSValue, LResp.json));
    if Assigned(FOnToast) then
      FOnToast('Saved child style "' + JStr(LSavedObj, 'name', LName) +
        '" with kept discovery (parent styles unchanged).', False);
  except
    on E: Exception do
      if Assigned(FOnToast) then FOnToast('Keep Discovery error: ' + E.Message, True);
    else
      if Assigned(FOnToast) then FOnToast('Keep Discovery error: network failure', True);
  end;
end;

procedure TStudioInpaintWorkbench.SelectWfcBridge(const AIdx: Integer);
begin
  FWfcSelectedBridgeIdx := AIdx;
  RenderWfcBridgesPanel;
end;

procedure TStudioInpaintWorkbench.RenderWfcBridgesPanel;
var
  LBridges, LContribs: TJSArray;
  LSvgEl, LListEl, LDetEl, LBadgeEl: TJSHTMLElement;
  LBr, LCntb: TJSObject;
  LBtn: TJSHTMLButtonElement;
  LNodeX, LNodeY: array[0..4] of Integer;
  LNodeKey, LNodeLbl: array[0..4] of String;
  LSvg, LKind, LOutcome, LStroke, LDash, LFromG, LToG, LRelId, LOrig, LHint, LSrcSpan, LHtml, LRecSrc, LStateBadge: String;
  I, J, LX1, LY1, LX2, LY2, LMidX, LMidY, LPhrIdx, LSteps, LDelta, LRecGp, LPropGp: Integer;
  LBrEnabled, LBrMuted: Boolean;
  LCallS, LCallE, LAnsS, LAnsE: Double;
  function FindNodeIdx(const AG: String): Integer;
  var
    K: Integer;
    LG: String;
  begin
    LG := LowerCase(AG);
    for K := 0 to 4 do
      if LNodeKey[K] = LG then Exit(K);
    Result := 0;
  end;
begin
  LSvgEl := El('wfc-bridges-svg');
  LListEl := El('wfc-bridges-list');
  LDetEl := El('wfc-bridge-detail');
  LBadgeEl := El('wfc-bridges-badge');
  if (LSvgEl = nil) or (LListEl = nil) or (LDetEl = nil) then Exit;

  LNodeKey[0] := 'phrase';      LNodeLbl[0] := 'Phrase';      LNodeX[0] := 110; LNodeY[0] := 44;
  LNodeKey[1] := 'arrangement'; LNodeLbl[1] := 'Arrangement'; LNodeX[1] := 320; LNodeY[1] := 34;
  LNodeKey[2] := 'harmony';     LNodeLbl[2] := 'Harmony';     LNodeX[2] := 530; LNodeY[2] := 44;
  LNodeKey[3] := 'bass';        LNodeLbl[3] := 'Bass';        LNodeX[3] := 170; LNodeY[3] := 120;
  LNodeKey[4] := 'percussion';  LNodeLbl[4] := 'Percussion';  LNodeX[4] := 470; LNodeY[4] := 120;

  LBridges := nil;
  if FWfcGraph <> nil then LBridges := JArr(FWfcGraph, 'bridges');
  if (LBridges = nil) or (LBridges.Length = 0) then
  begin
    if LBadgeEl <> nil then LBadgeEl.textContent := '0 bridges';
    LSvgEl.innerHTML := '<svg viewBox="0 0 640 156" role="img" aria-label="No active bridges">' +
      '<text x="320" y="84" text-anchor="middle" fill="#94a3b8" font-size="13">No traced musical bridges recorded on this take yet.</text></svg>';
    LListEl.innerHTML := '';
    LDetEl.textContent := 'Generate a take with learned motifs or two-bar pockets to inspect live Phrase <-> Arrangement and Bass <-> Kit bridges.';
    Exit;
  end;

  if (FWfcSelectedBridgeIdx < 0) or (FWfcSelectedBridgeIdx >= LBridges.Length) then
    FWfcSelectedBridgeIdx := 0;
  if LBadgeEl <> nil then
    LBadgeEl.textContent := IntToStr(LBridges.Length) + IfThen(LBridges.Length = 1, ' bridge', ' bridges');

  { Build interactive dark-neon SVG Purpose Graph + Visible Bridges diagram }
  LSvg := '<svg viewBox="0 0 640 156" role="img" aria-label="Purpose Graphs and Visible Bridges">';
  for I := 0 to LBridges.Length - 1 do
  begin
    LBr := TJSObject(LBridges[I]);
    LFromG := JStr(LBr, 'from_graph', 'phrase');
    LToG := JStr(LBr, 'to_graph', 'arrangement');
    LOutcome := JStr(LBr, 'outcome', '');
    LKind := JStr(LBr, 'kind', '');
    LX1 := LNodeX[FindNodeIdx(LFromG)];
    LY1 := LNodeY[FindNodeIdx(LFromG)];
    LX2 := LNodeX[FindNodeIdx(LToG)];
    LY2 := LNodeY[FindNodeIdx(LToG)];
    LMidX := (LX1 + LX2) div 2;
    LMidY := ((LY1 + LY2) div 2) - 18 + (I mod 3) * 14;
    if LKind = 'bass_kit_pocket' then
    begin
      LStroke := '#34d399';
      LDash := '';
    end
    else if LOutcome = 'played_linked' then
    begin
      LStroke := '#38bdf8';
      LDash := '';
    end
    else if LOutcome = 'arrangement_conflict' then
    begin
      LStroke := '#fbbf24';
      LDash := ' stroke-dasharray="6,4"';
    end
    else
    begin
      LStroke := '#64748b';
      LDash := ' stroke-dasharray="4,4"';
    end;
    LSvg := LSvg + '<path class="bridge-edge" data-br-idx="' + IntToStr(I) + '" d="M ' +
      IntToStr(LX1) + ' ' + IntToStr(LY1) + ' Q ' + IntToStr(LMidX) + ' ' + IntToStr(LMidY) +
      ' ' + IntToStr(LX2) + ' ' + IntToStr(LY2) + '" fill="none" stroke="' + LStroke + '"' + LDash +
      ' stroke-width="' + IfThen(I = FWfcSelectedBridgeIdx, '3.6', '2.2') +
      '" opacity="' + IfThen(I = FWfcSelectedBridgeIdx, '1', '0.72') + '"/>';
  end;
  for I := 0 to 4 do
  begin
    LSvg := LSvg + '<g><rect x="' + IntToStr(LNodeX[I] - 54) + '" y="' + IntToStr(LNodeY[I] - 16) +
      '" width="108" height="32" rx="10" fill="#0f172a" stroke="#334155" stroke-width="1.4"/>' +
      '<text x="' + IntToStr(LNodeX[I]) + '" y="' + IntToStr(LNodeY[I] + 4) +
      '" text-anchor="middle" fill="#e2e8f0" font-size="12" font-weight="600">' +
      EscH(LNodeLbl[I]) + '</text></g>';
  end;
  LSvg := LSvg + '</svg>';
  LSvgEl.innerHTML := LSvg;

  { Attach click handlers to SVG edges via bridge pills below (and SVG paths) }
  LListEl.innerHTML := '';
  for I := 0 to LBridges.Length - 1 do
  begin
    LBr := TJSObject(LBridges[I]);
    LKind := JStr(LBr, 'kind', '');
    LOutcome := JStr(LBr, 'outcome', '');
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.setAttribute('data-br-idx', IntToStr(I));
    LBtn.className := 'm5-bridge-pill' +
      IfThen(I = FWfcSelectedBridgeIdx, ' active', '') +
      IfThen(LOutcome = 'arrangement_conflict', ' is-conflict', '') +
      IfThen(LKind = 'bass_kit_pocket', ' is-pocket', '');
    LBtn.textContent := JStr(LBr, 'label', 'Bridge #' + IntToStr(I)) + ' · ' + LOutcome;
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    var
      LIdxStr: String;
    begin
      LIdxStr := TJSElement(AE.currentTarget).getAttribute('data-br-idx');
      SelectWfcBridge(StrToIntDef(LIdxStr, 0));
    end);
    LListEl.appendChild(LBtn);
  end;

  { Render selected Bridge detail + one-click Audition / Edit / Keep Discovery controls }
  LBr := TJSObject(LBridges[FWfcSelectedBridgeIdx]);
  LKind := JStr(LBr, 'kind', '');
  LOutcome := JStr(LBr, 'outcome', '');
  LRelId := JStr(LBr, 'relation_id', '');
  LOrig := JStr(LBr, 'origin', 'measured_source');
  LRecSrc := JStr(LBr, 'record_source', 'reconstructed_from_saved_plan');
  LBrEnabled := JBool(LBr, 'enabled', True);
  LBrMuted := JBool(LBr, 'bridge_muted', False);
  LHint := JStr(LBr, 'earlier_decision', '');
  LSrcSpan := JStr(LBr, 'source_span', '');
  LPhrIdx := Trunc(JNum(LBr, 'phrase_index', 0));

  LStateBadge := '';
  if LBrMuted then
    LStateBadge := ' · <span class="badge is-warning">Bridge Muted</span>'
  else if not LBrEnabled then
    LStateBadge := ' · <span class="badge is-warning">Bridge Disabled</span>';
  if LRecSrc = 'inspection_proposal' then
    LStateBadge := LStateBadge + ' · <span class="badge">Proposal (not recorded)</span>'
  else if LRecSrc = 'recorded_runtime' then
    LStateBadge := LStateBadge + ' · <span class="badge">Recorded Runtime</span>';

  LHtml := '<div><strong>' + EscH(JStr(LBr, 'label', '')) + '</strong> · <span class="badge">' +
    EscH(LOutcome) + '</span> · <span class="badge">' + EscH(LOrig) + '</span>' + LStateBadge + '</div>' +
    '<div class="muted">' + EscH(JStr(LBr, 'from_graph', '') + '.' + JStr(LBr, 'from_port', '') +
    ' <-> ' + JStr(LBr, 'to_graph', '') + '.' + JStr(LBr, 'to_port', '')) +
    ' · Bars ' + IntToStr(Trunc(JNum(LBr, 'start_bar', 0)) + 1) + '–' +
    IntToStr(Trunc(JNum(LBr, 'end_bar', 0)) + 1) +
    IfThen(LSrcSpan <> '', ' · src ' + EscH(LSrcSpan), '') + '</div>';

  if LKind = 'bass_kit_pocket' then
  begin
    LRecGp := Trunc(JNum(LBr, 'recorded_groove_index', -1));
    LPropGp := Trunc(JNum(LBr, 'proposed_groove_index', Trunc(JNum(LBr, 'chosen_groove_index', -1))));
    LHtml := LHtml + '<div>Pocket: <strong>' + EscH(JStr(LBr, 'chosen_bass_mode', '')) +
      '</strong> · recorded groove <strong>' + IfThen(LRecGp >= 0, 'gp_' + IntToStr(LRecGp), 'unrecorded') +
      '</strong>' +
      IfThen((LPropGp >= 0) and (LPropGp <> LRecGp), ' · inspection proposal <strong>gp_' + IntToStr(LPropGp) + '</strong>', '') +
      ' · shared accents: <strong>' + IntToStr(Trunc(JNum(LBr, 'shared_accent_steps', 0))) +
      '</strong>' + IfThen(JBool(LBr, 'used_transition_support', False), ' · two-bar transition active', '') + '</div>';
  end
  else if JBool(LBr, 'second_tail_varied', False) then
    LHtml := LHtml + '<div>Answer variation: <strong>' + EscH(JStr(LBr, 'second_tail_kind', '')) +
      '</strong> (' + IntToStr(Trunc(JNum(LBr, 'second_tail_pitch_delta', 0))) + ' st) · kit vel ' +
      IntToStr(Trunc(JNum(LBr, 'kit_velocity_pct', 100))) + '%</div>';

  if LHint <> '' then
    LHtml := LHtml + '<div class="is-warning">Earlier decision: ' + EscH(LHint) + '</div>';

  LContribs := JArr(LBr, 'contributions');
  if (LContribs <> nil) and (LContribs.Length > 0) then
  begin
    LHtml := LHtml + '<div class="m5-bridge-contribs">';
    for J := 0 to LContribs.Length - 1 do
    begin
      LCntb := TJSObject(LContribs[J]);
      LDelta := Trunc(JNum(LCntb, 'delta_milli', 0));
      LHtml := LHtml + '<span class="m5-bridge-contrib-tag">' +
        EscH(JStr(LCntb, 'behavior_id', '')) + ' ' +
        IfThen(LDelta >= 0, '+', '') + IntToStr(LDelta) + 'm (' +
        EscH(JStr(LCntb, 'origin', '')) + ')</span>';
    end;
    LHtml := LHtml + '</div>';
  end;

  LDetEl.innerHTML := LHtml;

  { Append live interactive action buttons for the selected bridge }
  LListEl := TJSHTMLElement(document.createElement('div'));
  LListEl.className := 'm5-bridge-actions';
  if LKind = 'call_answer' then
  begin
    LCallS := JNum(LBr, 'call_start_sec', 0.0);
    LCallE := JNum(LBr, 'call_end_sec', 0.0);
    LAnsS := JNum(LBr, 'answer_start_sec', 0.0);
    LAnsE := JNum(LBr, 'answer_end_sec', 0.0);
    if LCallE > LCallS then
    begin
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'mini-btn';
      LBtn.textContent := 'Audition Call (' + FmtSecMs(LCallS) + ')';
      AddWfcClick(LBtn, procedure(AE: TJSEvent) begin AuditionBridgeWindow(LCallS, LCallE); end);
      LListEl.appendChild(LBtn);
    end;
    if LAnsE > LAnsS then
    begin
      LBtn := TJSHTMLButtonElement(document.createElement('button'));
      LBtn.setAttribute('type', 'button');
      LBtn.className := 'mini-btn';
      LBtn.textContent := 'Audition Answer (' + FmtSecMs(LAnsS) + ')';
      AddWfcClick(LBtn, procedure(AE: TJSEvent) begin AuditionBridgeWindow(LAnsS, LAnsE); end);
      LListEl.appendChild(LBtn);
    end;

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.textContent := 'Prefer Answer';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    begin
      InsertBridgeDirective('prefer lead phrase ' + IntToStr(LPhrIdx) +
        ' relation "' + LRelId + '" answer weight 6 label "prefer_answer_p' + IntToStr(LPhrIdx) + '";');
    end);
    LListEl.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.textContent := 'Require Answer';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    begin
      InsertBridgeDirective('require lead phrase ' + IntToStr(LPhrIdx) +
        ' relation "' + LRelId + '" answer label "require_answer_p' + IntToStr(LPhrIdx) + '";');
    end);
    LListEl.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.textContent := 'Rest Before Answer (1 step)';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    begin
      LSteps := 1;
      InsertBridgeDirective('prefer harmony phrase ' + IntToStr(LPhrIdx) +
        ' relation "' + LRelId + '" rest_before_answer steps ' + IntToStr(LSteps) +
        ' weight 6 label "rest_before_answer_p' + IntToStr(LPhrIdx) + '";');
    end);
    LListEl.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.textContent := 'Mute Bridge Preview';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    begin
      InsertBridgeDirective('mute lead phrase ' + IntToStr(LPhrIdx) +
        ' relation "' + LRelId + '" answer label "mute_bridge_p' + IntToStr(LPhrIdx) + '";');
    end);
    LListEl.appendChild(LBtn);

    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.title := 'Explicitly save this relationship discovery into a new child style (parents remain immutable; playback & rating never mutate styles)';
    LBtn.textContent := 'Keep Discovery';
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    begin
      KeepBridgeDiscovery(LBr);
    end);
    LListEl.appendChild(LBtn);
  end
  else
  begin
    LBtn := TJSHTMLButtonElement(document.createElement('button'));
    LBtn.setAttribute('type', 'button');
    LBtn.className := 'mini-btn';
    LBtn.textContent := 'Prefer Active Bass at Bar ' + IntToStr(Trunc(JNum(LBr, 'start_bar', 0)) + 1);
    AddWfcClick(LBtn, procedure(AE: TJSEvent)
    var LB: Integer;
    begin
      LB := Trunc(JNum(LBr, 'start_bar', 0));
      InsertBridgeDirective('prefer bass bars ' + IntToStr(LB) + '..' + IntToStr(LB) +
        ' active weight 6 label "bass_pocket_b' + IntToStr(LB) + '";');
    end);
    LListEl.appendChild(LBtn);
  end;
  LDetEl.appendChild(LListEl);
end;

procedure TStudioInpaintWorkbench.InsertWfcTemplate(const AKind: String);
var
  LB0, LB1: Integer;
  LRole, LLine, LCur: String;
  LTa: TJSHTMLTextAreaElement;
begin
  LB0 := Max(0, SecToBarIndex(FSelStartSec));
  LB1 := Max(LB0, SecToBarIndex(Max(FSelStartSec, FSelEndSec - 0.01)));
  LRole := FWfcInspRole;
  if LRole = '' then LRole := 'lead';
  if AKind = 'prefer' then
  begin
    if (LRole = 'bass') then
      LLine := 'prefer bass bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' pitch 36..52 weight 5 label "deep_bass";'
    else if (LRole = 'lead') or (LRole = 'harmony') then
      LLine := 'prefer ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' pitch 60..76 weight 5 label "bright_' + LRole + '";'
    else
      LLine := 'prefer ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' active weight 5 label "boost_' + LRole + '";';
  end
  else if AKind = 'lock' then
  begin
    if (LRole = 'bass') then
      LLine := 'lock bass bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' pitch 36..52 label "lock_bass";'
    else if (LRole = 'lead') or (LRole = 'harmony') then
      LLine := 'lock ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' pitch 55..76 label "lock_' + LRole + '";'
    else
      LLine := 'lock ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' active label "lock_' + LRole + '";';
  end
  else if AKind = 'rest' then
    LLine := 'lock ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' rest label "tacet_' + LRole + '";'
  else
    LLine := 'forbid ' + LRole + ' bars ' + IntToStr(LB0) + '..' + IntToStr(LB1) + ' active label "forbid_' + LRole + '";';

  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa <> nil then
  begin
    LCur := Trim(LTa.value);
    if LCur <> '' then LTa.value := LCur + #10 + LLine
    else LTa.value := LLine;
    SaveWfcDraft;
  end;
end;

procedure TStudioInpaintWorkbench.ClearWfcEvaluationUI;
var
  LSoftEl, LHardEl: TJSHTMLElement;
begin
  FWfcLastEval := nil;
  FWfcEvalDraftRev := -1;
  FWfcEvalScript := '';
  LSoftEl := El('wfc-soft-banner');
  LHardEl := El('wfc-conflict-box');
  if LSoftEl <> nil then begin LSoftEl.innerHTML := ''; LSoftEl.setAttribute('hidden', 'hidden'); end;
  if LHardEl <> nil then begin LHardEl.innerHTML := ''; LHardEl.setAttribute('hidden', 'hidden'); end;
end;

function TStudioInpaintWorkbench.IsCurrentWfcDraft(const AJobId, APlanSha,
  ASubmitScript: String; const ASubmitRev: Integer): Boolean;
var
  LTa: TJSHTMLTextAreaElement;
  LCurStored: String;
  LCurRev: Integer;
  LCurCleared: Boolean;
begin
  Result := False;
  if (FJobId <> AJobId) or (JStr(FData, 'plan_sha256', '') <> APlanSha) then Exit;
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if (LTa = nil) or (Trim(LTa.value) <> Trim(ASubmitScript)) then Exit;
  if ReadWfcDraftFor(AJobId, APlanSha, LCurStored, LCurRev, LCurCleared) then
    Result := (not LCurCleared) and (LCurRev = ASubmitRev) and (Trim(LCurStored) = Trim(ASubmitScript))
  else
    Result := (FWfcDraftRev = ASubmitRev);
end;

procedure TStudioInpaintWorkbench.RenderWfcEvaluation(const AEvalObj: TJSObject; const AStatusPrefix: String;
  const ADraftRev: Integer; const ADraftScript: String);
var
  LSoftEl, LHardEl, LStatEl: TJSHTMLElement;
  LSofts, LHards, LRules: TJSArray;
  LItem: TJSObject;
  LHtml, LRuleList: String;
  I, J: Integer;
  LRelaxBtn: TJSHTMLButtonElement;
begin
  FWfcLastEval := AEvalObj;
  FWfcEvalDraftRev := ADraftRev;
  FWfcEvalScript := Trim(ADraftScript);
  LSoftEl := El('wfc-soft-banner');
  LHardEl := El('wfc-conflict-box');
  LStatEl := El('wfc-edit-status');
  if LSoftEl <> nil then begin LSoftEl.innerHTML := ''; LSoftEl.setAttribute('hidden', 'hidden'); end;
  if LHardEl <> nil then begin LHardEl.innerHTML := ''; LHardEl.setAttribute('hidden', 'hidden'); end;
  if AEvalObj = nil then Exit;

  LSofts := JArr(AEvalObj, 'soft_exceptions');
  if (LSoftEl <> nil) and (LSofts <> nil) and (LSofts.Length > 0) then
  begin
    LHtml := '<strong>Soft Exception (' + IntToStr(LSofts.Length) + ') — valid WFC alternatives remain:</strong><ul>';
    for I := 0 to LSofts.Length - 1 do
    begin
      LItem := TJSObject(LSofts[I]);
      LHtml := LHtml + '<li>' + EscH(JStr(LItem, 'reason', '')) + '</li>';
    end;
    LHtml := LHtml + '</ul>';
    LSoftEl.innerHTML := LHtml;
    LSoftEl.removeAttribute('hidden');
  end;

  LHards := JArr(AEvalObj, 'hard_contradictions');
  if (LHardEl <> nil) and (LHards <> nil) and (LHards.Length > 0) then
  begin
    LHtml := '<strong>Hard Contradiction Detected — Last Valid Audition Preserved:</strong>';
    for I := 0 to LHards.Length - 1 do
    begin
      LItem := TJSObject(LHards[I]);
      LRuleList := '';
      LRules := JArr(LItem, 'conflicting_rules');
      if LRules <> nil then
        for J := 0 to LRules.Length - 1 do
        begin
          if J > 0 then LRuleList := LRuleList + ' · ';
          LRuleList := LRuleList + String(LRules[J]);
        end;
      LHtml := LHtml + '<div><strong>' + EscH(JStr(LItem, 'pass_name', '')) + '</strong>: ' +
        EscH(JStr(LItem, 'reason', '')) + '</div>';
      if LRuleList <> '' then
        LHtml := LHtml + '<div>Conflicting rules: <code>' + EscH(LRuleList) + '</code></div>';
      LHtml := LHtml + '<div>Suggested relaxation: <em>' + EscH(JStr(LItem, 'suggested_relaxation', '')) + '</em></div>';
    end;
    LHardEl.innerHTML := LHtml;
    LRelaxBtn := TJSHTMLButtonElement(document.createElement('button'));
    LRelaxBtn.setAttribute('type', 'button');
    LRelaxBtn.className := 'btn btn-sm';
    LRelaxBtn.textContent := 'Relax Last Lock to Prefer & Re-Check';
    AddWfcClick(LRelaxBtn, procedure(AE: TJSEvent) begin RelaxLastHardLockAndRecheck; end);
    LHardEl.appendChild(LRelaxBtn);
    LHardEl.removeAttribute('hidden');
    if LStatEl <> nil then
      LStatEl.textContent := AStatusPrefix + 'Blocked by hard contradiction (parent audio untouched).';
  end
  else if LStatEl <> nil then
    LStatEl.textContent := AStatusPrefix + 'Valid WFC edit · Cells ' +
      IntToStr(Trunc(JNum(AEvalObj, 'start_cell', 0))) + '–' +
      IntToStr(Trunc(JNum(AEvalObj, 'end_cell', 0))) + '.';
end;

procedure TStudioInpaintWorkbench.RelaxLastHardLockAndRecheck;
var
  LTa: TJSHTMLTextAreaElement;
  LScript: TWfcEditScript;
  LErr: String;
  I: Integer;
begin
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa = nil then Exit;
  { Never relax a lock unless an active conflict evaluation exists AND matches the current draft! }
  if (FWfcLastEval = nil) or (FWfcEvalDraftRev < 0) or
     (not IsCurrentWfcDraft(FJobId, JStr(FData, 'plan_sha256', ''), FWfcEvalScript, FWfcEvalDraftRev)) then
  begin
    ClearWfcEvaluationUI;
    Exit;
  end;
  if not ParseWfcDirectionScript(LTa.value, LScript, LErr) then
  begin
    if El('wfc-edit-status') <> nil then El('wfc-edit-status').textContent := LErr;
    Exit;
  end;
  for I := High(LScript.Directives) downto 0 do
    if LScript.Directives[I].Strength in [wcsLock, wcsRequire, wcsForbid] then
    begin
      LScript.Directives[I].Strength := wcsPrefer;
      LScript.Directives[I].Weight := 6;
      Break;
    end;
  LTa.value := FormatWfcDirectionScript(LScript);
  SaveWfcDraft;
  EvaluateWfcDirections;
end;

procedure TStudioInpaintWorkbench.EvaluateWfcDirections;
var
  LTa: TJSHTMLTextAreaElement;
  LBody, LObj: TJSObject;
  LResp: TJSResponse;
  LScriptTxt, LSubJobId, LSubPlanSha, LErrTxt, LCurStored: String;
  LReqSeq, LSubmitRev: Integer;
  LCurCleared: Boolean;
begin
  if (FJobId = '') or (not Assigned(FFetch)) then Exit;
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa = nil then Exit;
  LScriptTxt := Trim(LTa.value);
  if LScriptTxt = '' then
  begin
    if El('wfc-edit-status') <> nil then El('wfc-edit-status').textContent := 'Enter a WFC direction script first.';
    Exit;
  end;
  LSubJobId := FJobId;
  LSubPlanSha := JStr(FData, 'plan_sha256', '');
  Inc(FWfcEvalReqSeq);
  LReqSeq := FWfcEvalReqSeq;
  if not ReadWfcDraftFor(LSubJobId, LSubPlanSha, LCurStored, LSubmitRev, LCurCleared) then
    LSubmitRev := FWfcDraftRev;
  LBody := TJSObject.new;
  LBody['parent_job_id'] := LSubJobId;
  LBody['origin'] := 'operator';
  LBody['wfc_script'] := LScriptTxt;
  if InpEl('inp-seed') <> nil then
    LBody['seed'] := StrToIntDef(InpEl('inp-seed').value, 2027);
  try
    LResp := await(TJSResponse, FFetch('/api/studio/wfc-evaluate', 'POST', TJSJSON.stringify(LBody)));
    if (LReqSeq <> FWfcEvalReqSeq) or (not IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev)) then Exit;
    if not LResp.ok then
    begin
      LErrTxt := Trim(String(await(JSValue, LResp.text)));
      if (LReqSeq <> FWfcEvalReqSeq) or (not IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev)) then Exit;
      if El('wfc-edit-status') <> nil then
        El('wfc-edit-status').textContent := 'Syntax/validation error: ' + LErrTxt;
      Exit;
    end;
    LObj := TJSObject(await(JSValue, LResp.json));
    if (LReqSeq <> FWfcEvalReqSeq) or (not IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev)) then Exit;
    RenderWfcEvaluation(LObj, 'Dry-run: ', LSubmitRev, LScriptTxt);
  except
    on E: Exception do
      if (LReqSeq = FWfcEvalReqSeq) and IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev) and
         (El('wfc-edit-status') <> nil) then
        El('wfc-edit-status').textContent := 'Evaluate error: ' + E.Message;
    else
      if (LReqSeq = FWfcEvalReqSeq) and IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev) and
         (El('wfc-edit-status') <> nil) then
        El('wfc-edit-status').textContent := 'Evaluate error: network failure';
  end;
end;

procedure TStudioInpaintWorkbench.ApplyWfcDirections;
var
  LTa: TJSHTMLTextAreaElement;
  LBody, LObj: TJSObject;
  LResp: TJSResponse;
  LScriptTxt, LRawTxt, LNewJobId, LSubJobId, LSubPlanSha, LCurStored: String;
  LReqSeq, LSubmitRev, LCurRev: Integer;
  LStillOnTake, LMatchesDraft, LCurCleared: Boolean;
begin
  if (FJobId = '') or (not Assigned(FFetch)) then Exit;
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa = nil then Exit;
  LScriptTxt := Trim(LTa.value);
  if LScriptTxt = '' then
  begin
    if El('wfc-edit-status') <> nil then El('wfc-edit-status').textContent := 'Enter a WFC direction script first.';
    Exit;
  end;
  LSubJobId := FJobId;
  LSubPlanSha := JStr(FData, 'plan_sha256', '');
  Inc(FWfcApplyReqSeq);
  LReqSeq := FWfcApplyReqSeq;
  SaveWfcDraftFor(LSubJobId, LSubPlanSha, LScriptTxt);
  if not ReadWfcDraftFor(LSubJobId, LSubPlanSha, LCurStored, LSubmitRev) then
    LSubmitRev := FWfcDraftRev;

  LBody := TJSObject.new;
  LBody['parent_job_id'] := LSubJobId;
  LBody['origin'] := 'operator';
  LBody['wfc_script'] := LScriptTxt;
  if InpEl('inp-seed') <> nil then
    LBody['seed'] := StrToIntDef(InpEl('inp-seed').value, 2027);
  if (InpEl('inp-commit-label') <> nil) and (Trim(InpEl('inp-commit-label').value) <> '') then
    LBody['label'] := Trim(InpEl('inp-commit-label').value);
  try
    LResp := await(TJSResponse, FFetch('/api/studio/wfc-edit', 'POST', TJSJSON.stringify(LBody)));
    LRawTxt := Trim(String(await(JSValue, LResp.text)));
    LStillOnTake := (FJobId = LSubJobId) and (JStr(FData, 'plan_sha256', '') = LSubPlanSha);
    LMatchesDraft := (LReqSeq = FWfcApplyReqSeq) and
      IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev);
    if LResp.status = 422 then
    begin
      if LMatchesDraft then
      begin
        try
          LObj := TJSObject(TJSJSON.parse(LRawTxt));
          RenderWfcEvaluation(LObj, 'Rejected: ', LSubmitRev, LScriptTxt);
        except
          if El('wfc-edit-status') <> nil then El('wfc-edit-status').textContent := LRawTxt;
        end;
      end
      else if Assigned(FOnToast) then
        FOnToast('Earlier WFC edit for ' + LSubJobId + ' was rejected (current draft preserved).', True);
      Exit;
    end;
    if not LResp.ok then
    begin
      if LMatchesDraft and (El('wfc-edit-status') <> nil) then
        El('wfc-edit-status').textContent := 'WFC edit failed (HTTP ' + IntToStr(LResp.status) + '): ' + LRawTxt
      else if Assigned(FOnToast) then
        FOnToast('Earlier WFC edit failed for ' + LSubJobId + ' (HTTP ' + IntToStr(LResp.status) + ').', True);
      Exit;
    end;
    LObj := TJSObject(TJSJSON.parse(LRawTxt));
    if LMatchesDraft and (JObj(LObj, 'evaluation') <> nil) then
      RenderWfcEvaluation(JObj(LObj, 'evaluation'), 'Queued: ', LSubmitRev, LScriptTxt);
    LNewJobId := JStr(LObj, 'job_id', '');
    if LNewJobId <> '' then
    begin
      RecordWfcSubmission(LNewJobId, LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev);
      { Clear stored draft ONLY if no newer draft revision or deliberate clear was saved while awaiting! }
      if ReadWfcDraftFor(LSubJobId, LSubPlanSha, LCurStored, LCurRev, LCurCleared) then
      begin
        if (not LCurCleared) and (LCurRev = LSubmitRev) and (Trim(LCurStored) = LScriptTxt) and
           ((not LStillOnTake) or (Trim(LTa.value) = LScriptTxt)) then
          ClearWfcDraftFor(LSubJobId, LSubPlanSha);
      end;
      if LStillOnTake then
      begin
        FPendingJobId := LNewJobId;
        FPendingParentJobId := LSubJobId;
      end;
      if Assigned(FOnJobSubmitted) then
        FOnJobSubmitted(LNewJobId, JStr(LObj, 'request_sha256', ''));
      if Assigned(FOnToast) then
        FOnToast('Queued WFC direction edit ' + LNewJobId, False);
    end;
  except
    on E: Exception do
      if (LReqSeq = FWfcApplyReqSeq) and
         IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev) and
         (El('wfc-edit-status') <> nil) then
        El('wfc-edit-status').textContent := 'Apply error: ' + E.Message;
    else
      if (LReqSeq = FWfcApplyReqSeq) and
         IsCurrentWfcDraft(LSubJobId, LSubPlanSha, LScriptTxt, LSubmitRev) and
         (El('wfc-edit-status') <> nil) then
        El('wfc-edit-status').textContent := 'Apply error: network failure';
  end;
end;

function TStudioInpaintWorkbench.WfcDraftKeyFor(const AJobId, APlanSha: String): String;
begin
  Result := '';
  if (AJobId = '') or not IsAuditionHash(APlanSha) then Exit;
  Result := 'pythian.studio.wfcdraft.v1.' + AJobId;
end;

function TStudioInpaintWorkbench.WfcDraftKey: String;
begin
  Result := '';
  if (FJobId = '') or (FData = nil) or (JStr(FData, 'job_id') <> FJobId) then Exit;
  Result := WfcDraftKeyFor(FJobId, JStr(FData, 'plan_sha256'));
end;

function TStudioInpaintWorkbench.ReadWfcDraftFor(const AJobId, APlanSha: String;
  out AScript: String; out ARev: Integer; out ACleared: Boolean): Boolean;
var
  LKey, LRaw: String;
  LVal: JSValue;
  LObj: TJSObject;
begin
  Result := False;
  AScript := '';
  ARev := 0;
  ACleared := False;
  LKey := WfcDraftKeyFor(AJobId, APlanSha);
  if LKey = '' then Exit;
  try
    LVal := window.sessionStorage.getItem(LKey);
  except
    Exit;
  end;
  if not isString(LVal) then Exit;
  LRaw := String(LVal);
  if (LRaw = '') or (Length(LRaw) > 20480) then Exit;
  try
    LVal := TJSJSON.parse(LRaw);
    if isObject(LVal) then
    begin
      LObj := TJSObject(LVal);
      if ValidWfcDraft(AJobId, APlanSha, LObj) then
      begin
        AScript := String(LObj['script']);
        ARev := Trunc(JNum(LObj, 'rev', 0));
        ACleared := False;
        Result := True;
      end
      else if ValidWfcDraftTombstone(AJobId, APlanSha, LObj) then
      begin
        AScript := '';
        ARev := Trunc(JNum(LObj, 'rev', 0));
        ACleared := True;
        Result := True;
      end;
    end;
  except
  end;
end;

function TStudioInpaintWorkbench.ReadWfcDraftFor(const AJobId, APlanSha: String;
  out AScript: String; out ARev: Integer): Boolean;
var
  LCleared: Boolean;
begin
  Result := ReadWfcDraftFor(AJobId, APlanSha, AScript, ARev, LCleared) and (not LCleared);
  if not Result then
  begin
    AScript := '';
    ARev := 0;
  end;
end;

function TStudioInpaintWorkbench.MaxWfcSubmittedRevFor(const AParentJobId, APlanSha: String): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(FWfcSubmissions) do
    if (FWfcSubmissions[I].ParentJobId = AParentJobId) and
       (FWfcSubmissions[I].PlanSha = APlanSha) and
       (FWfcSubmissions[I].DraftRevAtSubmit > Result) then
      Result := FWfcSubmissions[I].DraftRevAtSubmit;
end;

procedure TStudioInpaintWorkbench.SaveWfcDraftFor(const AJobId, APlanSha, AScript: String;
  const AForceRev: Integer);
var
  LKey, LPrevScript: String;
  LObj: TJSObject;
  LPrevRev, LSubRev, LBaseRev, LNextRev: Integer;
  LHadPrev, LPrevCleared: Boolean;
begin
  LKey := WfcDraftKeyFor(AJobId, APlanSha);
  if LKey = '' then Exit;
  try
    LHadPrev := ReadWfcDraftFor(AJobId, APlanSha, LPrevScript, LPrevRev, LPrevCleared);
    LSubRev := MaxWfcSubmittedRevFor(AJobId, APlanSha);
    LBaseRev := LSubRev;
    if LHadPrev and (LPrevRev > LBaseRev) then
      LBaseRev := LPrevRev;
    if Trim(AScript) = '' then
    begin
      if LHadPrev and LPrevCleared and (AForceRev < 0) then
        Exit;
      if LHadPrev or (LSubRev >= 0) or (AForceRev >= 0) then
      begin
        if AForceRev >= 0 then
          LNextRev := AForceRev
        else
        begin
          Inc(FWfcDraftRev);
          if LBaseRev >= FWfcDraftRev then
            FWfcDraftRev := LBaseRev + 1;
          LNextRev := FWfcDraftRev;
        end;
        LObj := TJSObject.new;
        LObj['job_id'] := AJobId;
        LObj['plan_sha256'] := APlanSha;
        LObj['script'] := '';
        LObj['rev'] := LNextRev;
        LObj['cleared'] := True;
        window.sessionStorage.setItem(LKey, TJSJSON.stringify(LObj));
      end
      else
        window.sessionStorage.removeItem(LKey);
    end
    else
    begin
      if AForceRev >= 0 then
        LNextRev := AForceRev
      else if LHadPrev and (not LPrevCleared) and (LPrevScript = AScript) then
        LNextRev := LPrevRev
      else
      begin
        Inc(FWfcDraftRev);
        if LBaseRev >= FWfcDraftRev then
          FWfcDraftRev := LBaseRev + 1;
        LNextRev := FWfcDraftRev;
      end;
      LObj := TJSObject.new;
      LObj['job_id'] := AJobId;
      LObj['plan_sha256'] := APlanSha;
      LObj['script'] := AScript;
      LObj['rev'] := LNextRev;
      window.sessionStorage.setItem(LKey, TJSJSON.stringify(LObj));
    end;
  except
    { Ignore storage denials gracefully; the editor still works in-memory. }
  end;
end;

procedure TStudioInpaintWorkbench.RecordWfcSubmission(const AJobId, AParentJobId, APlanSha,
  AScript: String; const ADraftRev: Integer);
var
  I, N: Integer;
begin
  if AJobId = '' then Exit;
  for I := 0 to High(FWfcSubmissions) do
    if FWfcSubmissions[I].SubmittedJobId = AJobId then
    begin
      FWfcSubmissions[I].ParentJobId := AParentJobId;
      FWfcSubmissions[I].PlanSha := APlanSha;
      FWfcSubmissions[I].ScriptText := AScript;
      FWfcSubmissions[I].DraftRevAtSubmit := ADraftRev;
      Exit;
    end;
  N := Length(FWfcSubmissions);
  if N >= 32 then
  begin
    for I := 0 to N - 2 do
      FWfcSubmissions[I] := FWfcSubmissions[I + 1];
    N := N - 1;
  end
  else
    SetLength(FWfcSubmissions, N + 1);
  FWfcSubmissions[N].SubmittedJobId := AJobId;
  FWfcSubmissions[N].ParentJobId := AParentJobId;
  FWfcSubmissions[N].PlanSha := APlanSha;
  FWfcSubmissions[N].ScriptText := AScript;
  FWfcSubmissions[N].DraftRevAtSubmit := ADraftRev;
end;

function TStudioInpaintWorkbench.TakeWfcSubmission(const AJobId: String;
  out ARec: TWfcSubmissionRec): Boolean;
var
  I, J: Integer;
begin
  Result := False;
  ARec := Default(TWfcSubmissionRec);
  for I := 0 to High(FWfcSubmissions) do
    if FWfcSubmissions[I].SubmittedJobId = AJobId then
    begin
      ARec := FWfcSubmissions[I];
      for J := I to High(FWfcSubmissions) - 1 do
        FWfcSubmissions[J] := FWfcSubmissions[J + 1];
      SetLength(FWfcSubmissions, Length(FWfcSubmissions) - 1);
      Exit(True);
    end;
end;

procedure TStudioInpaintWorkbench.SaveWfcDraft;
var
  LTa: TJSHTMLTextAreaElement;
begin
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if (LTa = nil) or (FData = nil) then Exit;
  { Any operator edit or deliberate clear invalidates older in-flight dry-run responses
    and clears stale conflict/relaxation UI so it can never mutate the newer script. }
  Inc(FWfcEvalReqSeq);
  ClearWfcEvaluationUI;
  SaveWfcDraftFor(FJobId, JStr(FData, 'plan_sha256'), LTa.value);
end;

procedure TStudioInpaintWorkbench.RestoreWfcDraft;
var
  LKey, LPlan, LRaw: String;
  LTa: TJSHTMLTextAreaElement;
  LVal: JSValue;
  LObj: TJSObject;
  LRev: Integer;
begin
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if LTa = nil then Exit;
  { Clear any prior take's unsent WFC script before checking this take's draft. }
  LTa.value := '';
  LKey := WfcDraftKey;
  if LKey = '' then Exit;
  LPlan := JStr(FData, 'plan_sha256');
  try
    LVal := window.sessionStorage.getItem(LKey);
  except
    Exit;
  end;
  if not isString(LVal) then Exit;
  LRaw := String(LVal);
  if (LRaw = '') or (Length(LRaw) > 20480) then Exit;
  try
    LVal := TJSJSON.parse(LRaw);
    if isObject(LVal) then
    begin
      LObj := TJSObject(LVal);
      if ValidWfcDraft(FJobId, LPlan, LObj) then
      begin
        LRev := Trunc(JNum(LObj, 'rev', 0));
        if LRev > FWfcDraftRev then FWfcDraftRev := LRev;
        LTa.value := String(LObj['script']);
        if El('wfc-edit-status') <> nil then
          El('wfc-edit-status').textContent := 'Restored unsent WFC draft for this take.';
        Exit;
      end
      else if ValidWfcDraftTombstone(FJobId, LPlan, LObj) then
      begin
        LRev := Trunc(JNum(LObj, 'rev', 0));
        if LRev > FWfcDraftRev then FWfcDraftRev := LRev;
        { Preserve the deliberate-clear tombstone so late failures from earlier submissions cannot repopulate. }
        Exit;
      end;
    end;
    window.sessionStorage.removeItem(LKey);
  except
    try window.sessionStorage.removeItem(LKey); except end;
  end;
end;

procedure TStudioInpaintWorkbench.ClearWfcDraftFor(const AJobId, APlanSha: String);
var
  LKey: String;
begin
  LKey := WfcDraftKeyFor(AJobId, APlanSha);
  if LKey = '' then Exit;
  try
    window.sessionStorage.removeItem(LKey);
  except
  end;
end;

procedure TStudioInpaintWorkbench.ClearWfcDraft;
begin
  if FData = nil then Exit;
  ClearWfcDraftFor(FJobId, JStr(FData, 'plan_sha256'));
end;

procedure TStudioInpaintWorkbench.PersistDrafts;
var
  LTa: TJSHTMLTextAreaElement;
begin
  { Visiting a take with an empty editor is not a deliberate discard action. }
  LTa := TJSHTMLTextAreaElement(El('wfc-script-input'));
  if (LTa <> nil) and (Trim(LTa.value) <> '') then SaveWfcDraft;
  RememberMixer(False);
end;

end.
