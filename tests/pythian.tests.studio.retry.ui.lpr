(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianStudioRetryUI;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

uses JS, SysUtils, pythian.studio.requests;

{ -VerifyCodec stages the actual browser program beside this Node test. Load
  just its Learn unit without starting the app, network or audio devices. }
type
  TNodeFS = class external name 'Object'
    function readFileSync(const APath, AEncoding: String): String;
  end;
  TNodeVM = class external name 'Object'
    procedure runInNewContext(const AProgram: String; const AContext: TJSObject);
  end;
  TStudioRTL = class external name 'Object'
    procedure run(const AUnit: String);
  end;
  TToneRigCodec = class external name 'Object'
    function EncodeRigToJS(ARig: TJSObject): TJSObject;
    function DecodeRigFromJS(AObj: TJSObject): TJSObject;
    function SanitizePickSeparation(const AInstrumentId: String;
      APhysicalStrings: Boolean; ARig: TJSObject): Boolean;
  end;
  TWorkspace = class external name 'Object'
    function CompleteJobList(AData: TJSObject): Boolean;
    function PendingSubmission(AWrite: TJSObject): TJSObject;
    function SubmittedHere(ATicket, ARow, AJob: TJSObject): Boolean;
    function SameTake(AJob, ACue: TJSObject): Boolean;
    function SameSource(AEntry, ASaved: TJSObject): Boolean;
    function ValidSlice(AEntry, ASaved: TJSObject): Boolean;
    function CapturePosition(ACue: TJSObject; ASeconds, AStart, AEnd: Double): TJSObject;
    function ResumeSeconds(ACue: TJSObject): Double;
    function ValidWfcDraft(const AJobId, APlanSha: String; ADraft: TJSObject): Boolean;
    function ValidWfcDraftTombstone(const AJobId, APlanSha: String; ADraft: TJSObject): Boolean;
  end;
  TMonitor = class external name 'Object'
    function CreateMonitorGain(AContext: TJSObject; ANominal: Double; ADestination: TJSObject): TJSObject;
  end;
  TProgressText = class external name 'Object'
    function StudioStageText(AStage: String): String;
  end;
  TRoll = class external name 'Object'
    function JobRollCells(AScore: TJSObject): TJSArray;
    function JobRollAttacks(AScore: TJSObject; APart: Integer): TJSArray;
    function JobAttackMap(AScore: TJSObject): String;
    function JobRollTapRow(AHeight: Integer; AY: Double): Double;
    function JobRollSeconds(AScore: TJSObject): Double;
    function JobBarSeconds(AScore: TJSObject; ABar: Integer): Double;
    function JobPhraseEndSeconds(AScore: TJSObject; AFirst, ALast: Integer): Double;
    function JobReplySeconds(AScore: TJSObject; AFirst, ALast, AStep: Integer): Double;
    function JobCymbalCues(AScore: TJSObject; ANote: Integer): TJSArray;
    function JobMotifCues(AScore: TJSObject; APhrases: TJSArray): TJSArray;
  end;
  TWorkbench = class external name 'Object' (TJSObject)
    function DispatchPlaylistLearn(AItems: TJSArray; const AFilter, ABaseId: String;
      AWeight: Integer; ASound: Boolean; const ASave: String; APopover, ABatch: Boolean): TJSPromise;
    function StartNoteLengthReperform: TJSPromise;
    procedure SyncReperformNoteLengths;
    function CreateInstance(const AConstructor: String; const AArgs: TJSArray): TWorkbench; external name '$create';
    procedure DrawSamplesTree;
    procedure HideLearnStylePopover;
    function ReadDurationSeconds(const ASelectId, ACustomId: String; ADefault: Integer): Integer;
    procedure BindMonitor;
    procedure BindPhraseMatch(const APrefix: String);
    function ReadIsolationMultiGraph(const APartPrefix, ALayerPrefix: String;
      var AMultiGraph: TJSObject; out AHasAnyEnabled: Boolean): Boolean;
    function AuditionSummary(AJob, AMasters: TJSObject; const AJobId, AMasterId,
      AQuestion, AETag: String; APart: Integer; AStartSec, AEndSec: Double): TJSObject;
    function AuditionMatches(AStored, ACurrent: TJSObject): Boolean;
    function CheckedReference(AJob: TJSObject; const AJobId, ATarget, ATag: String; APart: Integer): TJSObject;
    function CompareFrame(ACue: TJSObject): Double;
    function LinkedFrame(AFrom, ATo: TJSObject; ASeconds: Double): Double;
    function ActiveComparePin(ACue: TJSObject): Boolean;
    procedure BindPinLink;
    procedure BindComparePin(AIndex: Integer);
    procedure StoreComparePin(AIndex: Integer; ACue: TJSObject);
    procedure RememberReferenceClocks;
    function AuditionFragment(ACue: TJSObject): String;
    function ParseAuditionFragment(const AHash: String): TJSObject;
    procedure ShowHistoryPage(APage: Integer);
    procedure WatchGeneration(const AJobId, ARequest: String);
    function FinishTrackedJobs(out ABatchReady: Boolean): Boolean;
    procedure DrawGenerations;
    procedure ChooseGeneration(AButton: TJSObject);
    function SelectedTakeAvailable: Boolean;
    procedure CaptureWorkspace;
    procedure SetPlaybackJob(const AJob: String);
    procedure PlayRelativeQueue(ADelta: Integer);
    procedure MarkFitCue;
    procedure RestoreFitDraft(ADiscard: Boolean);
    procedure UpdateFitDraft;
    procedure UpdateQuestionDraft;
    procedure SyncListeningQuestion;
    procedure ClearPhraseLoop;
    procedure SyncPhraseLoop;
    procedure SetMixerView(AMixer: Boolean; AStart: Double);
    procedure RecallMixer;
    function MixerSettings: TJSObject;
    function MixerAsset(AJob, AHistory: TJSObject; APart: Integer): TJSObject;
    function MixerBufferMatches(AAsset: TJSObject; const ATag: String; ABuffer: JSValue): Boolean;
    function ApplyMixerSettings(AState: TJSObject): Boolean;
    procedure ResetMixer;
    function MixerCue(const AJobId: String): Double;
    function TransportDuration: Double;
    procedure PauseAudio;
    function MixerLoopActive: Boolean;
    function PlayingMixerTime(const AJobId: String): Double;
    function PrepareAudition(const ASlot: String; APlay: Boolean): Boolean;
    procedure ShowOpening(const APhrase: TJSObject);
    function StageHookEdit(const AIndex: Integer; const AJob, APlan: String): Boolean;
    function EntryMarkup(const AProduction, AScore: TJSObject): String;
    function SourceActivityMarkup(const AExtraction: TJSObject): String;
    function CheckedHookEdit: Boolean;
    function PassageRequest(const AJobId: String): TJSObject;
    procedure ClearHookEdit;
    function StageOpeningReturn(const AValue: String; ABacked: Boolean): Boolean;
    function ThemeSummary(APhrase: TJSObject): String;
    procedure ToggleSoloPart(APart: Integer);
    procedure MarkPhraseLoop(AEnd: Boolean);
    procedure ToggleScoreLoop(const AJobId: String; AFirst, ALast: Integer);
    procedure HandleVoxelSeek(ATimeSec: Double);
    function ReadOpening(const APrefix: String; var AGraph: TJSObject): Boolean;
    function RepeatPhrase(AEnded: Boolean): Boolean;
    procedure SyncPlayingUI;
    procedure RenderPhysicalModelingXRayCard(const AXRay: TJSObject);
    procedure SeekResult(AFraction: Double);
    procedure SyncSlicerAuditionUI;
    procedure SetPlayerFilters(const AFit, ADate: String);
    procedure SetPlayerFiltersOpen(AOpen: Boolean);
    function LoadWfcGraphSnapshot(ABar, AStep: Integer; const ARole, APassId: String): TJSPromise;
    function EvaluateWfcDirections: TJSPromise;
    function ApplyWfcDirections: TJSPromise;
    procedure NotifyRevisionFinished(const AJobId: String; AReady: Boolean);
    procedure RecordWfcSubmission(const AJobId, AParentJobId, APlanSha, AScript: String; ADraftRev: Integer);
    procedure RenderWfcGraphInspector;
    procedure SaveWfcDraft;
    procedure RestoreWfcDraft;
    procedure RelaxLastHardLockAndRecheck;
  end;

function Require(const AName: String): TJSObject; external name 'require';

var
  TestDir: String; external name '__dirname';
  GChecks: Integer;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise Exception.Create(AMessage);
  end;
  Inc(GChecks);
end;

procedure Rejected(const AJob: TJSObject; const AId: String);
var
  LRejected: Boolean;
begin
  LRejected := False;
  try
    StudioRetryWrite(AJob, AId);
  except
    on E: Exception do LRejected := True;
  end;
  Check(LRejected, 'Invalid retry must preserve the old run');
end;

procedure Run;
const
  CKinds: array[0..3] of String = ('instrumental_generate', 'instrumental_style',
    'instrumental_reperform', 'instrumental_regenerate');
var
  LJob: TJSObject;
  LRequest: TJSObject;
  LWrite: TJSObject;
  LBefore: String;
  LKind: String;
  I: Integer;
begin
  Rejected(nil, 'new');
  for I := 0 to High(CKinds) do
  begin
    LKind := CKinds[I];
    LJob := TJSObject(TJSJSON.parse('{"job_id":"old","project_id":"original",' +
      '"status":"failed","request":{"format":"pythian.studio.job.write.v1",' +
      '"job_id":"old","project_id":"original","project_revision":2,' +
      '"project_snapshot_sha256":"immutable","seeds":[79],"duration_ms":32000,' +
      '"instrumental":{"tempo_bpm":91,"multi_graph":{"directions":{"version":1,"wait_for_guitar":true}}},' +
      '"base_style_weight":0,"base_style_enrichment":75,"style_id":"lofi",' +
      '"style_blend":{"right_style_id":"chillwave","groove_weight":0.75},' +
      '"parent_job_id":"before","parent_plan_sha256":"plan",' +
      '"sound_design":{"lead":{"cutoff":900}},"note_edit":{"parts":["bass"]},' +
      '"style_source":{"resolved":"native"},"comparison_before":{"resolved":"native"},' +
      '"project_snapshot":{"private":"native"},"preparation":{"resolved":"native"},' +
      '"replay_source_job_id":"resolved","request_sha256":"resolved","worker_seconds":600}}'));
    LRequest := TJSObject(LJob['request']);
    LJob['kind'] := LKind;
    LRequest['kind'] := LKind;
    LBefore := TJSJSON.stringify(LJob);
    LWrite := StudioRetryWrite(LJob, 'new');
    Check((LWrite['job_id'] = 'new') and (LWrite['retry_of'] = 'old'), 'Explicit retry lineage');
    Check((LWrite['project_id'] = 'original') and (LWrite['project_revision'] = 2) and
      (LWrite['project_snapshot_sha256'] = 'immutable'), 'Original project revision stays frozen');
    Check(isUndefined(LWrite['project_snapshot']) and isUndefined(LWrite['request_sha256']) and
      isUndefined(LWrite['style_source']) and isUndefined(LWrite['comparison_before']) and
      isUndefined(LWrite['worker_seconds']) and isUndefined(LWrite['replay_source_job_id']) and
      isUndefined(LWrite['preparation']), 'Resolved worker inputs cannot be resubmitted as controls');
    Check(TJSJSON.stringify(LJob) = LBefore, 'Projection never edits the retained failure');
    if LKind = 'instrumental_style' then
    begin
      Check((TJSArray(LWrite['seeds'])[0] = 79) and (LWrite['duration_ms'] = 32000) and
        (TJSObject(LWrite['style_blend'])['groove_weight'] = 0.75), 'Frozen blend, seed and length');
      TJSObject(LWrite['style_blend'])['groove_weight'] := 0;
      Check(TJSJSON.stringify(LJob) = LBefore, 'Nested retry edits cannot mutate the old blend');
    end
    else if LKind = 'instrumental_generate' then
    begin
      Check(TJSObject(LWrite['instrumental'])['tempo_bpm'] = 91, 'Frozen experiment');
      Check(isUndefined(LWrite['style_id']), 'Experiment cannot acquire a saved style');
      Check((LWrite['base_style_weight'] = 0) and (LWrite['base_style_enrichment'] = 75),
        'Retry must preserve identity and enrichment separately');
      Check(Boolean(TJSObject(TJSObject(TJSObject(LWrite['instrumental'])['multi_graph'])['directions'])['wait_for_guitar']),
        'Retry must preserve the drum window');
    end
    else
    begin
      Check(isUndefined(LWrite['seeds']) and isUndefined(LWrite['duration_ms']) and
        isUndefined(LWrite['instrumental']), 'Followup keeps native parent-derived timing');
      Check((LWrite['parent_job_id'] = 'before') and (LWrite['parent_plan_sha256'] = 'plan'),
        'Followup binds its exact Before plan');
    end;
    LJob['status'] := 'running';
    Rejected(LJob, 'new');
    LJob['status'] := 'completed';
    Rejected(LJob, 'new');
    LJob['status'] := 'cancelled';
    Check(StudioRetryWrite(LJob, 'new')['retry_of'] = 'old', 'Stopped run can be explicitly retried');
    Rejected(LJob, 'old');
    LRequest['project_id'] := 'different';
    Rejected(LJob, 'new');
  end;
  WriteLn('Studio retry UI: ', GChecks, ' checks passed');
end;

procedure CheckStudio;
const
  LearnUnit = 'pythian.studio.learn';
var
  LFS: TNodeFS;
  LHtml: String;
  LContext, LUnits, LDocument, LElements, LMedia, LAudio, LClip, LTrigger: TJSObject;
  LApp: TWorkbench;

  procedure Ignore;
  begin
  end;

  function Element(const AId: String): TJSObject;
  var
    LEl: TJSObject;
  begin
    { Only registered controls exist. Capture event callbacks so assertions
      exercise the production handlers directly. }
    LEl := TJSObject.new;
    LEl['classList'] := TJSObject.new;
    TJSObject(LEl['classList'])['add'] := procedure(AName: String) begin LEl[AName] := True end;
    TJSObject(LEl['classList'])['remove'] := procedure(AName: String) begin LEl[AName] := False end;
    LEl['setAttribute'] := procedure(AName, AValue: String)
      begin LEl[AName] := AValue end;
    LEl['removeAttribute'] := procedure(AName: String)
      begin LEl[AName] := undefined end;
    LEl['hasAttribute'] := function(AName: String): Boolean
      begin Result := not isUndefined(LEl[AName]) end;
    LEl['focus'] := procedure
      begin LDocument['activeElement'] := LEl end;
    LEl['addEventListener'] := procedure(AName: String; ACallback: JSValue)
      begin LEl[AName] := ACallback end;
    LEl['querySelector'] := function: TJSObject begin Result := nil end;
    LEl['children'] := TJSArray.new;
    LEl['appendChild'] := procedure(AChild: TJSObject)
      begin
        TJSArray(LEl['children']).push(AChild);
        if AChild['aria-controls'] = 'learn-style-popover' then LTrigger := AChild;
      end;
    if AId <> '' then
    begin
      Check(Length(TJSString(LHtml).match(TJSRegExp.new('\sid\s*=\s*["'']' + AId + '["'']', 'g'))) = 1,
        'Expected one Studio control ' + AId);
      LElements[AId] := LEl;
    end;
    Result := LEl;
  end;

  procedure Setup;
  begin
    LFS := TNodeFS(Require('fs'));
    LHtml := LFS.readFileSync(TestDir + '/../www/studio.html', 'utf8');
    LElements := TJSObject.new;
    LDocument := TJSObject.new;
    LDocument['body'] := nil;
    LDocument['getElementById'] := function(AId: String): TJSObject
      begin
        if LElements.hasOwnProperty(AId) then Result := TJSObject(LElements[AId])
        else Result := nil;
      end;
    LDocument['createElement'] := function: TJSObject begin Result := Element('') end;
    LDocument['contains'] := function(ANode: TJSObject): Boolean begin Result := ANode = LTrigger end;
    LDocument['addEventListener'] := @Ignore;
    LAudio := Element('learn-result-audio');
    LAudio['error'] := nil;
    LClip := Element('slicer-audio');
    LMedia := TJSObject.new;
    LMedia['length'] := 2;
    LMedia['item'] := function(I: Integer): TJSObject
      begin if I = 0 then Result := LAudio else Result := LClip end;
    LDocument['querySelectorAll'] := function(ASelector: String): TJSObject
      begin
        if ASelector = 'audio, video' then Result := LMedia
        else Result := TJSObject(TJSArray.new);
      end;
    LContext := TJSObject.new;
    LContext['document'] := LDocument;
    LContext['window'] := LContext;
    LContext['MutationObserver'] := @Ignore;
    TNodeVM(Require('vm')).runInNewContext(LFS.readFileSync(TestDir + '/../www/studio.js', 'utf8'), LContext);
    TStudioRTL(LContext['rtl']).run(LearnUnit);
    LUnits := TJSObject(LContext['pas']);
    LApp := TWorkbench(TJSObject(LUnits[LearnUnit])['TStudioLearnWorkbench']).CreateInstance(
      'Create$1', TJSArray.new(nil, nil));
  end;

  procedure Fire(const AEl: TJSObject; const AEvent: String);
  var
    LEvent: TJSObject;
  begin
    Check(isFunction(AEl[AEvent]), 'Missing ' + AEvent + ' handler');
    LEvent := TJSObject.new;
    LEvent['currentTarget'] := AEl;
    LEvent['stopPropagation'] := @Ignore;
    TJSFunction(AEl[AEvent]).call(AEl, LEvent);
  end;

  procedure CheckMonitor;
  var
    LSlider, LMute, LStyle, LOutput, LGraph, LGain, LParam: TJSObject;
  begin
    Element('studio-monitor');
    LSlider := Element('monitor-volume');
    LMute := Element('btn-monitor-mute');
    LOutput := Element('monitor-value');
    LStyle := TJSObject.new;
    LStyle['setProperty'] := @Ignore;
    LSlider['style'] := LStyle;
    LGraph := TJSObject.new;
    LGain := TJSObject.new;
    LParam := TJSObject.new;
    LGain['gain'] := LParam;
    LGain['connect'] := @Ignore;
    LGraph['createGain'] := function: TJSObject begin Result := LGain end;
    TMonitor(LUnits['pythian.studio.monitor']).CreateMonitorGain(LGraph, 0.5, nil);
    LApp.BindMonitor;
    LSlider['value'] := '50';
    Fire(LSlider, 'input');
    Check((LAudio['volume'] = 0.5) and (LClip['volume'] = 0.5) and (LParam['value'] = 0.25),
      'Shared volume scales both audio players and preserves synth headroom');
    Fire(LMute, 'click');
    Check(Boolean(LClip['muted']) and Boolean(LAudio['muted']) and (LParam['value'] = 0) and
      (LMute['aria-pressed'] = 'true'), 'Mute applies to media and synthesized previews');
    Fire(LMute, 'click');
    Check((LSlider['value'] = '50') and (LOutput['textContent'] = '50%') and
      not Boolean(LClip['muted']) and (LParam['value'] = 0.25), 'Unmute restores volume');
  end;

  procedure CheckLeadAttackDynamics;
  var
    Codec: TToneRigCodec;
    Rig, Encoded, Input: TJSObject;
  begin
    Codec := TToneRigCodec(TJSObject(LUnits['pythian.studio.tonerig'])['TStudioToneRigModal']);
    Rig := Codec.DecodeRigFromJS(TJSObject.new);
    Check(Double(Rig['AttackDynamics']) = 1.0,
      'Legacy tone rigs keep every performed lead accent');
    Check((Double(Rig['PickSeparation']) = 0) and
      isUndefined(Codec.EncodeRigToJS(Rig)['pick_separation']),
      'Legacy tone rigs keep the existing player and omit pick separation');
    Input := TJSObject.new;
    Input['enabled'] := True;
    Input['preset_id'] := 'custom';
    Input['preset_label'] := 'Custom Rig';
    Input['attack_dynamics'] := 0.35;
    Rig := Codec.DecodeRigFromJS(Input);
    Encoded := Codec.EncodeRigToJS(Rig);
    Check(Abs(Double(Encoded['attack_dynamics']) - 0.35) < 0.000001,
      'Lead attack dynamics survives preset and request JSON');
    Input := TJSObject.new;
    Input['pick_separation'] := 0.65;
    Rig := Codec.DecodeRigFromJS(Input);
    Encoded := Codec.EncodeRigToJS(Rig);
    Check(Abs(Double(Encoded['pick_separation']) - 0.65) < 0.000001,
      'Physical pick separation survives preview, saved tone and reperform JSON');
    Check(Boolean(Rig['Enabled']),
      'A nonzero pick separation amount activates the rig without another toggle');
    Check(Codec.SanitizePickSeparation('clean-guitar', True, Rig) and
      (Abs(Double(Rig['PickSeparation']) - 0.65) < 0.000001),
      'Physical clean guitar keeps pick separation');
    Check(Codec.SanitizePickSeparation('picked-rock-bass', True, Rig),
      'Physical picked bass supports pick separation');
    Check(not Codec.SanitizePickSeparation('jazz-guitar', True, Rig) and
      (Double(Rig['PickSeparation']) = 0),
      'Hollowbody guitar clears unsupported pick separation');
    Input['pick_separation'] := 0.65;
    Rig := Codec.DecodeRigFromJS(Input);
    Check(not Codec.SanitizePickSeparation('fingered-ebass', True, Rig) and
      isUndefined(Codec.EncodeRigToJS(Rig)['pick_separation']),
      'Fingered bass clears unsupported pick separation');
    Rig := Codec.DecodeRigFromJS(Input);
    Check(not Codec.SanitizePickSeparation('acoustic-guitar', True, Rig) and
      isUndefined(Codec.EncodeRigToJS(Rig)['pick_separation']),
      'Acoustic guitar clears unsupported pick separation');
    Rig := Codec.DecodeRigFromJS(Input);
    Check(not Codec.SanitizePickSeparation('fuzz-guitar', False, Rig) and
      isUndefined(Codec.EncodeRigToJS(Rig)['pick_separation']),
      'Turning off physical strings clears pick separation');
    Input['enabled'] := False;
    Check(not Boolean(Codec.DecodeRigFromJS(Input)['Enabled']),
      'Reopening a disabled saved rig never switches its pick separation back on');
    Input['pick_separation'] := 0;
    Check(isUndefined(Codec.EncodeRigToJS(Codec.DecodeRigFromJS(Input))['pick_separation']),
      'Reset pick separation is omitted instead of changing legacy requests');
    Input['pick_separation'] := -2;
    Check(isUndefined(Codec.EncodeRigToJS(Codec.DecodeRigFromJS(Input))['pick_separation']),
      'Negative pick separation clamps to the omitted default');
    Input['pick_separation'] := 2;
    Check(Double(Codec.EncodeRigToJS(Codec.DecodeRigFromJS(Input))['pick_separation']) = 1,
      'Physical pick separation clamps at full touch');
    Input['attack_dynamics'] := -2;
    Check(Double(Codec.EncodeRigToJS(Codec.DecodeRigFromJS(Input))['attack_dynamics']) = 0,
      'Lead attack dynamics clamps at zero');
    Input['attack_dynamics'] := 2;
    Check(Double(Codec.EncodeRigToJS(Codec.DecodeRigFromJS(Input))['attack_dynamics']) = 1,
      'Lead attack dynamics clamps at one');
    Element('attack-dynamics');
    Element('attack-dynamics-depth');
    Element('attack-dynamics-value');
    Element('attack-dynamics-hint');
    Element('pick-separation');
    Element('pick-separation-depth');
    Element('pick-separation-value');
    Element('pick-separation-hint');
    Check((Pos('Performed accents only.', LHtml) > 0) and
      (Pos('velocity 80', LHtml) > 0) and (Pos('Timing and recorded pitch and tone settings stay in place.', LHtml) > 0),
      'Control explains its performed-lead scope and neutral medium touch');
    Check((Pos('Repeated physical picks only.', LHtml) > 0) and
      (Pos('0% keeps the existing player', LHtml) > 0) and
      (Pos('100% gives the full picked touch when the same note repeats on the same string', LHtml) > 0) and
      (Pos('Works with clean, crunch or fuzz guitar and picked bass.', LHtml) > 0) and
      (Pos('Held notes, legato, synths and drums are unchanged.', LHtml) > 0),
      'Pick separation explains its physical repeated-note scope and neutral default');
    Check((Pos('studio.js?v=150', LHtml) > 0) and (Pos('studio.css?v=122', LHtml) > 0),
      'Studio publishes fresh script and style assets');
    Check((Pos('id="wfc-bridges-panel"', LHtml) > 0) and (Pos('id="wfc-bridges-svg"', LHtml) > 0),
      'Studio exposes interactive Graph Bridges and Musical Relationships SVG panel');
    Check((Pos('id="btn-wfc-follow-transport"', LHtml) > 0) and (Pos('id="inpaint-hook-kinship-badge"', LHtml) > 0),
      'Studio exposes transport-synced WFC inspector and hook kinship badge');
    Check((Pos('value="vary">Vary if it returns', LHtml) > 0) and
      (Pos('value="vary-pin">Vary at bar', LHtml) > 0) and
      (Pos('Without one, WFC can retain the hook or use its usual variation.', LHtml) > 0),
      'Studio exposes answer variation and its unchanged fallback');
  end;

  procedure CheckNoteLengthOnly;
  var
    Bass, Harmony, Lead, BassValue, Job, Response, Active: TJSObject;
    Calls: Integer;
    Status: String;
  begin
    Bass := Element('reperf-note-length-bass');
    Harmony := Element('reperf-note-length-harmony');
    Lead := Element('reperf-note-length-lead');
    BassValue := Element('reperf-note-length-bass-value');
    Element('reperf-note-length-harmony-value');
    Element('reperf-note-length-lead-value');
    Element('btn-reperf-note-length');
    Element('global-job-bar');
    Bass['value'] := '100';
    Harmony['value'] := '100';
    Lead['value'] := '100';
    LApp.SyncReperformNoteLengths;
    Check(BassValue['textContent'] = '100%', 'Default note length remains visibly unlimited');

    Active := TJSObject(TJSJSON.parse('{"can_reperform":true,"job_id":"take-parent",' +
      '"project_id":"project-a","project_revision":7,"project_snapshot_sha256":"snapshot-a",' +
      '"plan_sha256":"plan-a","instruments":["untouched","untouched","untouched"]}'));
    LApp['FOnline'] := True;
    LApp['FActiveXRay'] := Active;
    LApp['ClearErrorBanner'] := @Ignore;
    LApp['PollActiveJob'] := @Ignore;
    LApp['WatchGeneration'] := @Ignore;
    Status := '';
    LApp['SetLearnStatus'] := procedure(AMessage: String; AError: Boolean; ABusy: Boolean)
      begin Status := AMessage end;
    Calls := 0;
    Job := nil;
    LApp['ApiFetch'] := function(APath, AMethod, ABody: String): TJSObject
      begin
        Inc(Calls);
        Check((APath = '/api/studio/job') and (AMethod = 'POST'),
          'Note-length action uses the ordinary Studio job transport');
        Job := TJSObject(TJSJSON.parse(ABody));
        Response := TJSObject.new;
        Response['ok'] := True;
        Response['json'] := function: TJSObject
          begin
            Result := TJSObject.new;
            Result['job_id'] := Job['job_id'];
            Result['request_sha256'] := StringOfChar('a', 64);
          end;
        Result := Response;
      end;

    LApp.StartNoteLengthReperform;
    Check((Calls = 0) and (Pos('no editable performed score', Status) > 0),
      'Older takes without a performed score cannot apply a length edit');
    Active['can_limit_note_length'] := True;
    LApp.StartNoteLengthReperform;
    Check((Calls = 0) and (Pos('Shorten at least one', Status) > 0),
      'Default 100% limits are omitted instead of creating a no-op child');
    Bass['value'] := '24';
    LApp.StartNoteLengthReperform;
    Check((Calls = 0) and (LDocument['activeElement'] = Bass),
      'Out-of-range note length stays visible and focuses its correction');

    Bass['value'] := '70';
    Harmony['value'] := '85';
    Lead['value'] := '100';
    LApp.SyncReperformNoteLengths;
    LApp.StartNoteLengthReperform;
    Check((Calls = 1) and (Job <> nil), 'One note-length action submits one child job');
    Check((Length(TJSObject.keys(Job)) = 9) and
      (Job['format'] = 'pythian.studio.job.write.v1') and
      (Job['kind'] = 'instrumental_reperform') and
      (Job['project_id'] = 'project-a') and (Job['project_revision'] = 7) and
      (Job['project_snapshot_sha256'] = 'snapshot-a') and
      (Job['parent_job_id'] = 'take-parent') and (Job['parent_plan_sha256'] = 'plan-a'),
      'Limits-only request contains exactly its identity and immutable parent binding');
    Check((TJSArray(Job['note_length_pct']).length = 3) and
      (TJSArray(Job['note_length_pct'])[0] = 70) and
      (TJSArray(Job['note_length_pct'])[1] = 85) and
      (TJSArray(Job['note_length_pct'])[2] = 100),
      'Limits-only request posts ordered bass, harmony and lead percentages');
    Check(isUndefined(Job['instruments']) and isUndefined(Job['enabled_parts']) and
      isUndefined(Job['harmonic_clash_guard']) and isUndefined(Job['physical_strings']) and
      isUndefined(Job['physical_drums']) and isUndefined(Job['physical_quality']) and
      isUndefined(Job['adaptive_timbre_enabled']) and isUndefined(Job['adaptive_timbre_pct']) and
      isUndefined(Job['percussion_kit']) and isUndefined(Job['orchestration_mode']) and
      isUndefined(Job['aux_percussion']) and isUndefined(Job['variant_label']) and
      isUndefined(Job['role_rigs']) and isUndefined(Job['drum_rig']),
      'Limits-only comparison cannot inherit hidden re-render controls');
  end;

  function DurationOptions(const AId: String): String;
  var
    LSelector, LOption: TJSRegExp;
    LSelectTag, LValue: TJSObject;
  begin
    LSelector := TJSRegExp.new('<select\b[^>]*\sid\s*=\s*["'']' + AId + '["''][^>]*>([\s\S]*?)</select>');
    LSelectTag := LSelector.execFull(LHtml);
    Check(LSelectTag <> nil, 'Missing duration selector ' + AId);
    LOption := TJSRegExp.new('<option\b[^>]*\svalue\s*=\s*["'']([^"'']+)["'']', 'g');
    Result := '|';
    repeat
      LValue := LOption.execFull(String(LSelectTag['1']));
      if LValue = nil then Break;
      Result := Result + String(LValue['1']) + '|';
    until False;
  end;

  procedure CheckWholeRecording;
  var
    LPop, LDuration, LShared, LItem: TJSObject;
    LChoices: String;
  begin
    LChoices := DurationOptions('learn-pop-duration');
    Check((LChoices = DurationOptions('learn-duration')) and
      (Pos('|75|', LChoices) > 0) and (Pos('|90|', LChoices) > 0) and (Pos('|custom|', LChoices) > 0),
      'Direct Learn and its dispatch selector must offer the same lengths');
    Element('samples-tree-list');
    LPop := Element('learn-style-popover');
    LPop['hidden'] := 'hidden';
    LDuration := Element('learn-pop-duration');
    LShared := Element('learn-duration');
    LShared['value'] := '75';
    TJSArray(LApp['FEntries']).push(TJSJSON.parse('{"entry_id":"track-a","frame_count":441001,"sample_rate":44100}'));
    LApp.DrawSamplesTree;
    Check(LTrigger <> nil, 'Whole-recording Learn available without opening a clip');
    Fire(LTrigger, 'click');
    Check(TJSArray(LApp['FLearnPopItems']).length = 1, 'One Learn item for one recording');
    LItem := TJSObject(TJSArray(LApp['FLearnPopItems'])[0]);
    Check(Boolean(LItem['WholeTrack']) and (LItem['Id'] = 'track-a') and
      (LItem['StartFrame'] = 0) and (LItem['EndFrame'] = 441001) and (LItem['SampleRate'] = 44100),
      'Learn uses the exact whole recording');
    Check(isUndefined(LPop['hidden']) and (LDocument['activeElement'] = LDuration),
      'Learn opens at output length');
    Check((LDuration['value'] = '75') and
      (LApp.ReadDurationSeconds('learn-pop-duration', 'learn-pop-duration-custom', 32) = 75),
      'Longer audition length survives opening');
    LDuration['value'] := '90';
    Check(LApp.ReadDurationSeconds('learn-pop-duration', 'learn-pop-duration-custom', 32) = 90,
      'Direct Learn reads a ninety-second output');
    LApp.HideLearnStylePopover;
    Check((LDocument['activeElement'] = LTrigger) and not isUndefined(LPop['hidden']),
      'Closing Learn returns focus to its exact trigger');
  end;

  procedure CheckPlayback;
  var
    LClipButton, LStageButton, LEnd, LNote, LRole, LPosition: TJSObject;
    procedure CheckSoloToggle;
    var
      LPlay: JSValue;
      LTarget: Integer;
    begin
      LPlay := LApp['PlayResultPart'];
      LApp['PlayResultPart'] := procedure(APart: Integer; APlay: Boolean)
        begin LTarget := APart end;
      try
        LApp['FResultPart'] := 2;
        LApp['FResultAudioSlot'] := 'after';
        LTarget := -1;
        LApp.ToggleSoloPart(2);
        Check(LTarget = 6, 'Selecting the soloed lead returns to the mix');
        LApp.ToggleSoloPart(0);
        Check(LTarget = 0, 'Selecting a different stem goes directly to that part');
        LApp['FResultAudioSlot'] := 'orig';
        LApp.ToggleSoloPart(2);
        Check(LTarget = 2, 'A source audition cannot toggle off a rendered part');
        LTarget := -1;
        LApp.ToggleSoloPart(-1);
        LApp.ToggleSoloPart(6);
        Check(LTarget = -1, 'Ignore invalid solo controls');
      finally
        LApp['PlayResultPart'] := LPlay;
        LApp['FResultPart'] := 6;
        LApp['FResultAudioSlot'] := 'after';
      end;
    end;
    { Simulate completing each audio load. PrepareAudition owns the mapping
      between the mix/stems, source recording and parent track clocks. }
    procedure Switch(const ASlot: String; ATime, AExpected: Double);
    begin
      LAudio['currentTime'] := ATime;
      LApp['FPendingSeekSec'] := -1;
      Check(LApp.PrepareAudition(ASlot, False) and (LApp['FPendingSeekSec'] = AExpected),
        'Audition restores its own position in ' + ASlot);
      LApp['FResultAudioSlot'] := ASlot;
    end;
  begin
    CheckSoloToggle;
    LClipButton := Element('btn-slicer-audition');
    LStageButton := Element('btn-np-play');
    Element('btn-loop-start');
    LEnd := Element('btn-loop-end');
    Element('btn-loop-clear');
    LApp.SetPlaybackJob('take-1');
    LAudio['src'] := 'mix.wav';
    LAudio['duration'] := 75;
    LAudio['ended'] := False;
    LAudio['paused'] := False;
    LClip['src'] := 'sample.wav';
    LClip['paused'] := True;
    LApp.SyncPlayingUI;
    LApp.SyncSlicerAuditionUI;
    Check(Boolean(LStageButton['playing']) and (LClipButton['playing'] = False), 'Only Stage is playing');
    LClip['paused'] := False;
    LAudio['paused'] := True;
    LApp.SyncPlayingUI;
    LApp.SyncSlicerAuditionUI;
    Check(Boolean(LClipButton['playing']) and (LStageButton['playing'] = False), 'Only the clip is playing');
    LApp['FResultAudioSlot'] := 'after';
    LAudio['currentTime'] := 0;
    Check(not LApp.PrepareAudition('orig', True), 'Paused at zero stays paused on Source');
    LApp['FPendingSeekSec'] := -1;
    LAudio['duration'] := 0;
    LApp['FResultAudioSlot'] := 'orig';
    LApp['FPendingSeekSec'] := 3;
    LApp.SeekResult(0.2);
    Check((LApp['FPendingSeekSec'] = -1) and (LApp['FPendingSeekFrac'] = 0.2),
      'An early scrub supersedes the automatic reference cue');
    Check(not LApp.PrepareAudition('after', True) and (LApp['FPendingSeekFrac'] = -1),
      'A pending source seek cannot leak into the mix or start playback');
    LApp['FResultAudioSlot'] := 'after';
    LApp['FPendingSeekSec'] := -1;
    LAudio['duration'] := 75;
    LApp.SeekResult(0.2);
    Check(LAudio['currentTime'] = 15, 'A ready track seeks on its actual clock');
    LAudio['currentTime'] := 23.5;
    Check(not LApp.PrepareAudition('after', True) and (LApp['FPendingSeekSec'] = 23.5),
      'A paused mix stays paused at the same time on a stem');
    LClip['paused'] := True;
    LAudio['paused'] := False;
    Switch('orig', 24, 0);
    Switch('before', 9, 0);
    Switch('after', 3.5, 24);
    Switch('orig', 25, 9);
    Switch('before', 10, 3.5);
    Switch('after', 4, 25);
    LAudio['currentTime'] := 8;
    LApp.MarkPhraseLoop(False);
    Check(LEnd['disabled'] = False, 'Start enables the end marker');
    LAudio['currentTime'] := 8.49;
    LApp.MarkPhraseLoop(True);
    Check((LAudio['currentTime'] = 8.49) and not LApp.RepeatPhrase(False),
      'Too-short loop leaves the playhead and end marker alone');
    LAudio['currentTime'] := 8.5;
    LApp.MarkPhraseLoop(True);
    Check(LAudio['currentTime'] = 8, 'Setting a half-second loop cues its start');
    LAudio['currentTime'] := 8.5;
    LAudio['paused'] := True;
    Check(not LApp.RepeatPhrase(False), 'Loop does not fight a paused seek');
    LAudio['paused'] := False;
    LApp['FIsSeeking'] := True;
    Check(not LApp.RepeatPhrase(False), 'An active seek takes priority over looping');
    LApp['FIsSeeking'] := False;
    Check(LApp.RepeatPhrase(False) and (LAudio['currentTime'] = 8), 'Loop at the boundary');
    LApp['FPlayQueue'] := TJSArray.new('take-1');
    LPosition := Element('seat-position');
    LApp.PlayRelativeQueue(1);
    Check((LPosition['textContent'] = '1 / 1') and (LAudio['currentTime'] = 8) and
      (LApp['FResultJobId'] = 'take-1'), 'Next must never escape a one-take audition or restart it');
    LNote := Element('fit-note-input');
    LNote['value'] := 'Listen again';
    LRole := Element('np-part');
    LRole['textContent'] := 'Snare';
    LApp['FFitJobId'] := 'take-1';
    LAudio['error'] := nil;
    LApp.MarkFitCue;
    Check((Pos('Listen again [Snare ', String(LNote['value'])) = 1) and
      (Pos('–', String(LNote['value'])) > 0), 'Review must mark the selected phrase without erasing the note');
    Switch('orig', 8, 10);
    LAudio['currentTime'] := 12;
    Check(not LApp.RepeatPhrase(False) and (LAudio['currentTime'] = 12), 'Take loop never cuts the source');
    LApp.SetPlaybackJob('take-2');
    LApp.MarkFitCue;
    Check((LNote['value'] = '') and (LApp['FFitJobId'] = ''), 'New take must not inherit the previous review');
    LApp['FResultAudioSlot'] := 'after';
    Check(not LApp.RepeatPhrase(False) and Boolean(LEnd['disabled']), 'A new take clears both markers');
    Switch('orig', 1, 0);
  end;

  procedure CheckReviewDrafts;
  var
    Note, Style, Question, Prompt, Discard, Context, Saved, StagePrompt, Review: TJSObject;
    procedure LoadTake(const AId, APlan, ANote: String);
    begin
      LApp.SetPlaybackJob(AId);
      LApp['FFitJobId'] := AId;
      LApp['FFitPlan'] := APlan;
      Saved := TJSObject.new;
      Saved['rating'] := 'unreviewed';
      Saved['style'] := 'Saved style';
      Saved['note'] := ANote;
      LApp['FFitSaved'] := Saved;
      LApp.RestoreFitDraft(False);
      LApp.SyncListeningQuestion;
    end;
  begin
    Note := TJSObject(LElements['fit-note-input']);
    Style := Element('fit-style-input');
    Question := Element('audition-question');
    Prompt := Element('compare-question');
    StagePrompt := Element('seat-draft-question');
    Review := Element('seat-review');
    Discard := Element('fit-discard');
    Context := Element('fit-context');
    LApp['FOnline'] := True;
    LoadTake('first', 'plan-a', 'first saved note');
    Note['value'] := 'first edit';
    Style['value'] := 'changed';
    LApp['FFitRating'] := 'close';
    LApp.UpdateFitDraft;
    Question['value'] := 'First question?';
    LApp.UpdateQuestionDraft;
    Check(isUndefined(Discard['hidden']) and (Prompt['textContent'] = 'First question?'), 'Current prompt and explicit discard');
    Check((StagePrompt['textContent'] = 'First question?') and not isUndefined(Review['data-draft']),
      'Stage shows the working question and marks the draft');
    LoadTake('second', 'plan-b', 'second saved note');
    Check(isUndefined(Review['data-draft']), 'No draft indicator on a fresh take');
    Check((Note['value'] = 'second saved note') and (Question['value'] = '') and
      not isUndefined(Prompt['hidden']), 'Second take never inherits the first question or note');
    Note['value'] := 'second edit';
    LApp.UpdateFitDraft;
    LoadTake('first', 'plan-a', 'first saved note');
    Check((Note['value'] = 'first edit') and (Style['value'] = 'changed') and (LApp['FFitRating'] = 'close') and
      (Question['value'] = 'First question?'), 'A/B restores the matching draft');
    LoadTake('first', 'plan-a', 'updated elsewhere');
    Check((Note['value'] = 'first edit') and (Pos('newer review', String(Context['textContent'])) > 0),
      'An external change is visible before replacing a saved review');
    Note['value'] := 'revised edit';
    LApp.UpdateFitDraft;
    LoadTake('first', 'plan-a', 'updated elsewhere');
    Check((Note['value'] = 'revised edit') and (Pos('newer review', String(Context['textContent'])) > 0),
      'Editing a conflicting draft does not erase the warning');
    LApp.RestoreFitDraft(True);
    Check((Note['value'] = 'updated elsewhere') and (Style['value'] = 'Saved style') and
      (LApp['FFitRating'] = 'unreviewed') and (Question['value'] = 'First question?'), 'Discard only rating and metadata edits');
    LoadTake('second', 'different-plan', 'new performance');
    Check(Note['value'] = 'new performance', 'Replaced plan cannot inherit a stale draft');
    LoadTake('second', 'plan-b', 'second saved note');
    Check(Note['value'] = 'second edit', 'Discard leaves the other take alone');
    LApp.RestoreFitDraft(True);
  end;

  procedure CheckGenerationReturn;
  var
    Dialog, Count, Host, Remote, Local, Batch, Failed, Stopped, Button: TJSObject;
    BatchReady: Boolean;
    Page: Integer;
    Jobs: TJSArray;
    HTML: String;

    function AddRun(const Id, Status: String; const IsMine: Boolean): TJSObject;
    begin
      Result := TJSObject(TJSJSON.parse('{"kind":"instrumental_generate","provenance":{"display_title":"Small <wave>"}}'));
      Result['job_id'] := Id;
      Result['status'] := Status;
      Result['request_sha256'] := StringOfChar('b', 64);
      Jobs.push(Result);
      if IsMine then LApp.WatchGeneration(Id, String(Result['request_sha256']))
      else TJSObject(LApp['FTrackedActiveIds'])[Id] := True;
    end;

    procedure Uninterrupted;
    begin
      Check((LApp['FResultJobId'] = 'listening') and (LApp['FActiveXRayJobId'] = 'listening') and
        (LApp['FLoopStart'] = 18.25) and (LApp['FLoopEnd'] = 23) and (LAudio['paused'] = False),
        'A completion or failure must never switch or pause an active comparison');
    end;

  begin
    Element('btn-studio-runs');
    Element('runs-activity');
    Dialog := Element('studio-runs');
    Host := Element('runs-list');
    Count := Element('runs-count');
    Dialog['open'] := False;
    Dialog['close'] := procedure begin Dialog['open'] := False end;
    Host['scrollTop'] := 0;
    Jobs := TJSArray.new;
    LApp['FJobs'] := Jobs;
    LApp['FActiveXRayJobId'] := 'listening';
    LApp['FResultJobId'] := 'listening';
    LApp['FLoopStart'] := 18.25;
    LApp['FLoopEnd'] := 23;
    LAudio['paused'] := False;
    Batch := AddRun('batch-a', 'running', True);
    LApp['FBatchJobId'] := 'batch-a';
    LApp['FBatchLearnDone'] := 0;
    Local := AddRun('from-here', 'queued', True);
    Remote := AddRun('from-elsewhere', 'completed', False);
    Check(LApp.FinishTrackedJobs(BatchReady) and not BatchReady and (LApp['FBatchLearnDone'] = 0),
      'Another device cannot advance the local batch');
    LApp.DrawGenerations;
    Check(Count['textContent'] = '', 'Remote completion is not an unread local result');
    Uninterrupted;
    Dialog['open'] := True;
    LApp.DrawGenerations;
    HTML := String(Host['innerHTML']);
    Check((Pos('Queued', HTML) > 0) and (Pos('Rendering', HTML) > 0) and
      (Pos('data-run="batch-a"', HTML) = 0), 'Pending takes are distinct and cannot be opened');
    Check((Pos('<wave>', HTML) = 0) and (Pos('&lt;wave&gt;', HTML) > 0), 'Escape source titles in Runs');
    Dialog['open'] := False;
    Local['status'] := 'completed';
    Batch['status'] := 'completed';
    Remote := AddRun('other-last', 'completed', False);
    Check(LApp.FinishTrackedJobs(BatchReady) and BatchReady and (LApp['FBatchLearnDone'] = 1),
      'Simultaneous results advance the exact local batch once');
    Check(not LApp.FinishTrackedJobs(BatchReady) and not BatchReady, 'Repeated snapshots cannot advance twice');
    LApp.DrawGenerations;
    Check(Count['textContent'] = '2', 'Only the two local completions signal new results');
    Uninterrupted;
    Failed := AddRun('failed-here', 'failed', True);
    Failed['error_message'] := 'Missing <source>';
    Stopped := AddRun('stopped-here', 'cancelled', True);
    LApp['FBatchJobId'] := 'stopped-here';
    Check(LApp.FinishTrackedJobs(BatchReady) and not BatchReady, 'Stopped batch cannot launch another run');
    LApp.DrawGenerations;
    Check(Count['textContent'] = '4', 'Stopped and failed results are discoverable after polling');
    Dialog['open'] := True;
    LApp.DrawGenerations;
    HTML := String(Host['innerHTML']);
    Check((Pos('data-run="from-here"', HTML) > 0) and (Pos('data-run="from-here"', HTML) <
      Pos('data-run="other-last"', HTML)) and (Pos('data-action="open"', HTML) > 0),
      'Show this tab first even if a remote run finished later');
    Check((Pos('Stopped', HTML) > 0) and (Pos('Failed', HTML) > 0) and
      (Pos('Missing &lt;source&gt;', HTML) > 0) and (Pos('data-action="retry"', HTML) > 0),
      'Offer an explicit retry for stopped and failed work with safe error text');
    Check(Count['textContent'] = '', 'Reading Runs clears the indicator');
    LApp['FOnline'] := True;
    Button := Element('');
    Button['getAttribute'] := function(AName: String): String begin Result := String(Button[AName]) end;
    Button['data-run'] := 'from-here';
    Button['data-action'] := 'open';
    Button['data-hash'] := Local['request_sha256'];
    Local['request_sha256'] := StringOfChar('c', 64);
    LApp.ChooseGeneration(Button);
    Uninterrupted;
    LApp.DrawGenerations;
    Check(Count['textContent'] = '', 'A replacement request cannot generate a new local notification');
    Count := Element('jobs-count');
    Element('jobs-newer');
    Element('jobs-older');
    for Page := 1 to 55 do Remote := AddRun('later-' + IntToStr(Page), 'completed', False);
    LApp.ShowHistoryPage(2);
    Check((Count['textContent'] = '51–61 of 61') and (TJSObject(LElements['jobs-older'])['disabled'] = True),
      'Last history page includes old results');
    LApp['FJobsSearchFilter'] := 'from-here';
    LApp.ShowHistoryPage(0);
    Check(Count['textContent'] = '1–1 of 1', 'Search includes the oldest results before pagination');
    LApp['FJobsSearchFilter'] := '';
    LApp['FJobsStatusFilter'] := 'cancelled';
    LApp.ShowHistoryPage(5);
    Check((Count['textContent'] = '1–1 of 1') and (TJSObject(LElements['jobs-newer'])['disabled'] = True),
      'Clamp a stale page and find an old cancelled job');
    Uninterrupted;
    LApp['FOnline'] := False;
    LAudio['paused'] := True;
  end;

  procedure CheckLearnSnapshot; async;
  var
    Items: TJSArray;
    Item, Job, Inst, Graph: TJSObject;
    Calls: Integer;
  begin
    try
    Setup;
    Element('learn-duration')['value'] := '32';
    Element('learn-pop-duration')['value'] := '60';
    Element('bulk-seed')['value'] := '1234';
    Element('ctrl-bpm')['value'] := '111';
    Element('ctrl-tonic')['value'] := '2';
    Element('learn-pop-hook')['checked'] := False;
    Element('learn-pop-replies')['value'] := 'through';
    Element('learn-pop-enrichment')['value'] := '75';
    Item := TJSObject(TJSJSON.parse('{"Kind":"recording","Id":"source","Categories":"example",' +
      '"Title":"Example","FrameCount":480000,"SampleRate":48000,"WholeTrack":true,"Influence":100}'));
    Item['SnapshotSha'] := StringOfChar('a', 64);
    Items := TJSArray.new;
    Items.push(Item);
    Job := nil;
    Calls := 0;
    LApp['FOnline'] := True;
    LApp['ClearErrorBanner'] := @Ignore;
    LApp['SetLearnStatus'] := @Ignore;
    LApp['PollActiveJob'] := @Ignore;
    LApp['WatchGeneration'] := @Ignore;
    LApp['ApiFetch'] := function(APath, AMethod, ABody: String): TJSObject
      var Request: TJSObject;
      begin
        Inc(Calls);
        Result := TJSObject.new;
        Result['ok'] := True;
        Request := TJSObject(TJSJSON.parse(ABody));
        if APath = '/api/studio/project' then
        begin
          { The operator starts setting up another take before the project
            response is read. This must not change the job being assembled. }
          TJSObject(LElements['learn-pop-replies'])['value'] := 'auto';
          TJSObject(LElements['learn-pop-enrichment'])['value'] := '25';
          TJSObject(LElements['bulk-seed'])['value'] := '9876';
          Result['json'] := function: TJSObject
            begin
              Result := TJSObject.new;
              Result['project_id'] := Request['project_id'];
              Result['revision'] := 1;
              Result['snapshot_sha256'] := StringOfChar('c', 64);
            end;
        end
        else if APath = '/api/studio/job' then
        begin
          Job := Request;
          Result['json'] := function: TJSObject begin Result := Request end;
        end;
      end;
    await(JSValue, LApp.DispatchPlaylistLearn(Items, '', 'prior', 0, True, '', True, False));
    Check((Calls = 2) and (Job <> nil), 'One Learn action creates one project and one job');
    Check((Job['duration_ms'] = 60000) and (TJSArray(Job['seeds'])[0] = 1234),
      'The submitted recording keeps its duration and seed');
    Check((Job['base_style_id'] = 'prior') and (Job['base_style_weight'] = 0) and
      (Job['base_style_sound'] = False) and (Job['base_style_enrichment'] = 75),
      'A later modal edit cannot change submitted drum enrichment or sound');
    Inst := TJSObject(Job['instrumental']);
    Graph := TJSObject(Inst['multi_graph']);
    Check((Graph <> nil) and (TJSObject(Graph['directions'])['replies'] = 'through'),
      'Opening directions use the choice made before saving the project');
    TJSObject(LElements['learn-pop-hook'])['checked'] := True;
    Element('learn-pop-error')['hidden'] := 'hidden';
    Element('learn-pop-start')['value'] := '9';
    Element('learn-pop-end')['value'] := '1';
    TJSObject(LElements['learn-pop-end'])['closest'] := function: TJSObject begin Result := nil end;
    await(JSValue, LApp.DispatchPlaylistLearn(Items, '', '', 50, True, '', True, False));
    Check(Calls = 2, 'Invalid opening coordinates must not orphan a saved project');
    Check((LDocument['activeElement'] = LElements['learn-pop-end']) and
      (TJSObject(LElements['learn-pop-end'])['aria-invalid'] = 'true') and
      isUndefined(TJSObject(LElements['learn-pop-error'])['hidden']),
      'Keep invalid Learn input and its correction in the active dialog');
    CheckNoteLengthOnly;
    WriteLn('PASS Learn submission timing checks');
    WriteLn('PASS ', GChecks, ' Studio control checks');
    except
      on E: Exception do
      begin
        WriteLn('Learn submission check failed: ', E.Message);
        raise;
      end;
    end;
  end;

  procedure CheckPendingSubmissions;
  var
    Workspace: TWorkspace;
    Write, Ticket, Row, Job, Request: TJSObject;
  begin
    Workspace := TWorkspace(LUnits['pythian.studio.workspace']);
    Row := TJSObject(TJSJSON.parse('{"format":"pythian.studio.jobs.v1","count":0,"jobs":[]}'));
    Check(Workspace.CompleteJobList(Row), 'An explicitly empty job collection is authoritative');
    Row['count'] := 1;
    Check(not Workspace.CompleteJobList(Row), 'Keep the current take for a truncated listing');
    Row['jobs'] := TJSJSON.parse('[{"job_id":"a","status":"completed"}]');
    Check(not Workspace.CompleteJobList(Row), 'An unidentified render cannot evict a take');
    TJSObject(TJSArray(Row['jobs'])[0])['request_sha256'] := StringOfChar('a', 64);
    Check(Workspace.CompleteJobList(Row), 'Accept a complete job collection with request IDs');
    Check(not Workspace.CompleteJobList(TJSObject.new), 'Reject a response without a catalog');
    Write := TJSObject(TJSJSON.parse('{"format":"pythian.studio.job.write.v1","job_id":"take-7",' +
      '"kind":"instrumental_generate","seeds":[2026],"instrumental":{"level":76},"label":"Sea mist"}'));
    Ticket := Workspace.PendingSubmission(Write);
    Check((Ticket <> nil) and (Length(String(Ticket['digest'])) = 64) and
      (Pos('Sea mist', TJSJSON.stringify(Ticket)) = 0) and isUndefined(Ticket['request']),
      'Store field names and a digest without a replayable body');
    Row := TJSObject(TJSJSON.parse('{"job_id":"take-7","kind":"instrumental_generate","status":"running"}'));
    Row['request_sha256'] := StringOfChar('b', 64);
    Job := TJSObject(TJSJSON.parse(TJSJSON.stringify(Row)));
    Request := TJSObject(TJSJSON.parse(TJSJSON.stringify(Write)));
    Request['saved_extra'] := 'server field';
    Job['request'] := Request;
    Check(Workspace.SubmittedHere(Ticket, Row, Job), 'Recover a lost reply from the matching full request');
    Request['seeds'] := TJSJSON.parse('[2027]');
    Check(not Workspace.SubmittedHere(Ticket, Row, Job), 'Reject a new seed at the original ID');
    Request['seeds'] := Write['seeds'];
    TJSObject(Request['instrumental'])['level'] := 78;
    Check(not Workspace.SubmittedHere(Ticket, Row, Job), 'Reject a nested sound change');
    Request['instrumental'] := Write['instrumental'];
    Request['job_id'] := 'reused';
    Check(not Workspace.SubmittedHere(Ticket, Row, Job), 'Reject borrowed request fields from another run');
    Request['job_id'] := 'take-7';
    Row['request_sha256'] := StringOfChar('a', 64);
    Check(not Workspace.SubmittedHere(Ticket, Row, Job), 'Reject a changed snapshot while recovering');
    Row['request_sha256'] := Job['request_sha256'];
    Check(not Workspace.SubmittedHere(TJSObject.new, Row, Job), 'Never adopt a stale unverified ticket');
    JSDelete(Request, 'label');
    Check(not Workspace.SubmittedHere(Ticket, Row, Job), 'Missing fields cannot be recovered');
    Write['kind'] := 'library_discover';
    Check(Workspace.PendingSubmission(Write) = nil, 'Keep unrelated requests out of Runs');
  end;

  procedure CheckWorkspace;
  var
    Workspace: TWorkspace;
    Row, Slice, Full, Cue: TJSObject;
  begin
    Workspace := TWorkspace(LUnits['pythian.studio.workspace']);
    Row := TJSObject(TJSJSON.parse('{"entry_id":"first","sample_rate":44100,"frame_count":1323000}'));
    Row['entry_snapshot_sha256'] := StringOfChar('a', 64);
    Slice := TJSObject(TJSJSON.parse(TJSJSON.stringify(Row)));
    Slice['start'] := 100;
    Slice['end'] := 1323000;
    Slice['left'] := 50;
    Slice['right'] := 1323000;
    Slice['cursor'] := 101;
    Slice['markers'] := TJSArray.new(200, 1000);
    Check(Workspace.ValidSlice(Row, Slice), 'Allow the exact recording and last exclusive frame');
    Row['entry_snapshot_sha256'] := StringOfChar('b', 64);
    Check(not Workspace.ValidSlice(Row, Slice), 'Changed recording at the same ID');
    Row['entry_snapshot_sha256'] := Slice['entry_snapshot_sha256'];
    Row['sample_rate'] := 48000;
    Check(not Workspace.SameSource(Row, Slice), 'Changed input clock');
    Row['sample_rate'] := 44100;
    Check(not Workspace.ValidSlice(nil, Slice), 'Removed recording');
    Slice['left'] := 1323000;
    Check(not Workspace.ValidSlice(Row, Slice), 'Reject empty viewport');
    Slice['left'] := 50;
    Slice['markers'] := TJSArray.new(1000, 200);
    Check(not Workspace.ValidSlice(Row, Slice), 'Reject reversed markers');
    Slice['markers'] := TJSArray.new(200, 3000000);
    Check(not Workspace.ValidSlice(Row, Slice), 'Reject marker past the recording');
    Full := TJSObject(TJSJSON.parse('{"sample_rate":48000,"frame_count":480000,"question":"Private","start_frame":0,"end_frame":480000}'));
    Cue := Workspace.CapturePosition(Full, 4.25, 2.125, 5.375);
    Check((Cue['start_frame'] = 102000) and (Cue['end_frame'] = 258000) and (Workspace.ResumeSeconds(Cue) = 4.25),
      'Workspace restores the playhead within its loop');
    Check((Full['start_frame'] = 0) and (Full['question'] = 'Private') and (Cue['question'] <> 'Private'),
      'Do not mutate a receipt or copy the question to a bookmark');
    Cue['resume_frame'] := 258000;
    Check(Workspace.ResumeSeconds(Cue) < 0, 'Exclusive loop end is not a resume point');
    Cue['resume_frame'] := '102000';
    Check(Workspace.ResumeSeconds(Cue) < 0, 'Ignore non-numeric saved positions');
    Cue := Workspace.CapturePosition(Full, 479999 / 48000, -1, -1);
    Check(Cue['resume_frame'] = 479999, 'Preserve final frame in a release tail');
    Check(Workspace.CapturePosition(Full, 11, 8, 11) = nil, 'Reject a loop outside the take');
    Check(Workspace.ResumeSeconds(Workspace.CapturePosition(Full, 5, 2, 5)) = 2,
      'Wrap at the exclusive endpoint on capture');
    Row['job_id'] := 'first';
    Row['status'] := 'completed';
    Row['request_sha256'] := StringOfChar('3', 64);
    Cue['job_id'] := Row['job_id'];
    Cue['request_sha256'] := Row['request_sha256'];
    Check(Workspace.SameTake(Row, Cue), 'Reopen the original completed request');
    Check(not Workspace.SameTake(nil, Cue), 'A missing take must not select the latest render');
    Row['job_id'] := 'second';
    Check(not Workspace.SameTake(Row, Cue), 'Keep a similar take separate');
    Row['job_id'] := 'first';
    Row['status'] := 'running';
    Check(not Workspace.SameTake(Row, Cue), 'Never resume from a partial render');
    Row['status'] := 'completed';
    Row['request_sha256'] := StringOfChar('4', 64);
    Check(not Workspace.SameTake(Row, Cue), 'A replacement at the same ID belongs to a different request');
    Cue := TJSObject.new;
    Cue['job_id'] := 'first';
    Cue['plan_sha256'] := StringOfChar('a', 64);
    Cue['script'] := 'prefer lead bars 2..4 active weight 5;';
    Check(Workspace.ValidWfcDraft('first', StringOfChar('a', 64), Cue),
      'Restore WFC direction draft when job_id and plan_sha256 match');
    Check(not Workspace.ValidWfcDraft('second', StringOfChar('a', 64), Cue),
      'Reject WFC direction draft for a different take');
    Check(not Workspace.ValidWfcDraft('first', StringOfChar('b', 64), Cue),
      'Reject stale WFC direction draft after plan hash changes');
    Cue['script'] := '   ';
    Check(not Workspace.ValidWfcDraft('first', StringOfChar('a', 64), Cue),
      'Ignore blank WFC direction draft');
  end;

  procedure CheckWorkspaceTransitions;
  var
    Draft, Cue, Job: TJSObject;
  begin
    Draft := TJSObject.new;
    Draft['tab'] := 'library';
    Draft['cue'] := '#listen=previously-verified';
    TJSObject(LApp['FTabDrafts'])['workspace'] := Draft;
    Cue := TJSObject.new;
    Cue['job_id'] := 'switching';
    LApp['FWorkspaceCue'] := Cue;
    LApp['FResultJobId'] := 'switching';
    LApp['FResultAudioSlot'] := 'after';
    LApp['FVisibleTab'] := 'compose';
    LApp['FListingReady'] := True;
    LAudio['readyState'] := 0;
    LAudio['error'] := nil;
    LApp.CaptureWorkspace;
    Draft := TJSObject(TJSObject(LApp['FTabDrafts'])['workspace']);
    Check((Draft['tab'] = 'compose') and (Draft['cue'] = '#listen=previously-verified'),
      'Audio transition keeps the safe tab and last verified cue');

    LApp['FWorkspaceCue'] := nil;
    LApp['FJobs'] := TJSArray.new;
    Check(not LApp.SelectedTakeAvailable, 'A removed selected take is invalid in a polling snapshot');
    Job := TJSObject(TJSJSON.parse('{"job_id":"switching","status":"completed"}'));
    Job['request_sha256'] := StringOfChar('a', 64);
    TJSArray(LApp['FJobs']).push(Job);
    Cue := TJSObject.new;
    Cue['job_id'] := 'switching';
    Cue['request_sha256'] := StringOfChar('b', 64);
    LApp['FWorkspaceCue'] := Cue;
    Check(not LApp.SelectedTakeAvailable, 'A replacement request cannot retain stale selected audio');
    Cue['request_sha256'] := Job['request_sha256'];
    Check(LApp.SelectedTakeAvailable, 'The exact completed request remains selected');
  end;

  procedure CheckBackingLayers(const APrefix: String);
  var
    Parts, Layers: String;
    Groove, Motifs, Match, Entries, Graph: TJSObject;
    Any: Boolean;
  begin
    Parts := APrefix + '-part-';
    Layers := APrefix + '-layer-';
    Groove := Element(Layers + 'groove');
    Motifs := Element(Layers + 'motifs');
    Match := Element(Layers + 'match');
    Entries := Element(Layers + 'entries');
    Entries['checked'] := True;
    Groove['checked'] := True;
    Motifs['checked'] := True;
    Match['checked'] := False;
    LApp.BindPhraseMatch(Layers);
    Graph := nil;
    Check(LApp.ReadIsolationMultiGraph(Parts, Layers, Graph, Any) and Any and
      (Graph = nil), 'Leave plain jobs unchanged');
    Entries['checked'] := False;
    Check(LApp.ReadIsolationMultiGraph(Parts, Layers, Graph, Any) and
      (Graph['disable_learned_entries'] = True) and isUndefined(Graph['disable_learned_groove']),
      'Compare an opening without losing learned rhythm');
    Entries['checked'] := True;
    Graph := nil;
    Match['checked'] := True;
    Check(LApp.ReadIsolationMultiGraph(Parts, Layers, Graph, Any) and
      (Graph['match_phrase_backing'] = True), 'Send a phrase preference only when chosen');
    Groove['checked'] := False;
    Fire(Groove, 'change');
    Check((Match['disabled'] = True) and (Match['checked'] = False),
      'Removing groove must clear the experiment');
    Graph := nil;
    Match['checked'] := True;
    Check(LApp.ReadIsolationMultiGraph(Parts, Layers, Graph, Any) and
      (Graph['disable_learned_groove'] = True) and isUndefined(Graph['match_phrase_backing']),
      'A stale hidden selection must not pair without groove');
    Motifs['checked'] := False;
    Fire(Motifs, 'change');
    Groove['checked'] := True;
    Fire(Groove, 'change');
    Check(Match['disabled'] = True, 'No phrase pairing without motifs');
    Motifs['checked'] := True;
    Fire(Motifs, 'change');
    Check((Match['disabled'] = False) and (Match['checked'] = False), 'Re-enable without opting in');
  end;

  procedure CheckRequiredOpening(const APrefix, ALayerPrefix: String);
  var
    Graph, Directions, Hook, Figure, Replies, StartAt, EndAt, Follow, Contour,
      Breaks, Wait, Boundary, Returns, ReturnBar, Groove, Motifs, Match: TJSObject;
  begin
    Hook := Element(APrefix + '-hook'); Hook['checked'] := False;
    Figure := Element(APrefix + '-figure'); Figure['checked'] := False;
    Replies := Element(APrefix + '-replies'); Replies['value'] := 'auto';
    StartAt := Element(APrefix + '-start'); StartAt['value'] := '0';
    EndAt := Element(APrefix + '-end'); EndAt['value'] := '12';
    Follow := Element(APrefix + '-follow'); Follow['checked'] := True;
    Contour := Element(APrefix + '-contour'); Contour['value'] := 'pairs';
    Breaks := Element(APrefix + '-breaks'); Breaks['value'] := 'auto';
    Wait := Element(APrefix + '-wait'); Wait['checked'] := True;
    Boundary := Element(APrefix + '-boundary'); Boundary['value'] := '0';
    Returns := Element(APrefix + '-returns'); Returns['value'] := 'auto';
    ReturnBar := Element(APrefix + '-bar'); ReturnBar['value'] := '9';
    Groove := Element(ALayerPrefix + 'groove'); Groove['checked'] := True;
    Motifs := Element(ALayerPrefix + 'motifs'); Motifs['checked'] := True;
    Match := Element(ALayerPrefix + 'match'); Match['checked'] := False;
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and (Graph = nil),
      'Opening rhythm requirement must default to omitted');

    Figure['checked'] := True;
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil),
      'A required figure cannot silently enable an opening');
    Hook['checked'] := True;
    EndAt['value'] := '0';
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil),
      'A required figure needs an explicit focused passage');

    EndAt['value'] := '12';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and (Graph <> nil),
      'Focused required figure should be accepted');
    Directions := TJSObject(Graph['directions']);
    Check((Directions['require_figure'] = True) and
      isUndefined(Graph['match_phrase_backing']),
      'Required figure is explicit and independent from Match phrasing');

    Groove['checked'] := False;
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil) and
      (Groove['checked'] = False) and (Motifs['checked'] = True),
      'A layer conflict must explain the next action without changing settings');
    Groove['checked'] := True;
    Figure['checked'] := False;
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and
      isUndefined(TJSObject(Graph['directions'])['require_figure']),
      'Suggested opening must omit the hard requirement');

    Returns['value'] := 'vary';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and (Graph <> nil),
      'A varied automatic return should be accepted with a followed contour');
    Directions := TJSObject(Graph['directions']);
    Check((Directions['develop_answer'] = True) and
      isUndefined(Directions['return_bar']) and (Directions['follow_contour'] = True),
      'Automatic variation must request an answer without pinning its placement');

    Returns['value'] := 'vary-pin';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and (Graph <> nil),
      'A varied pinned return should use the existing placement field');
    Directions := TJSObject(Graph['directions']);
    Check((Directions['develop_answer'] = True) and (Directions['return_bar'] = 9),
      'Pinned variation lost its answer request or return bar');

    Groove['checked'] := False;
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil),
      'A varied return must not run without learned groove evidence');
    Groove['checked'] := True;
    Motifs['checked'] := False;
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil),
      'A varied return must not run without learned motif evidence');
    Motifs['checked'] := True;

    Returns['value'] := 'pin';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and
      isUndefined(TJSObject(Graph['directions'])['develop_answer']),
      'An unchanged pinned return must not request a developed answer');
    Returns['value'] := 'auto';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and
      isUndefined(TJSObject(Graph['directions'])['develop_answer']),
      'The default return mode must omit answer development');
    Returns['value'] := 'off';
    Graph := nil;
    Check(LApp.ReadOpening(APrefix, Graph) and
      isUndefined(TJSObject(Graph['directions'])['develop_answer']),
      'Opening only must not request a developed answer');

    Contour['value'] := 'free';
    Returns['value'] := 'vary';
    Graph := nil;
    Check(not LApp.ReadOpening(APrefix, Graph) and (Graph = nil) and
      (Contour['value'] = 'free') and (Returns['value'] = 'vary'),
      'Answer variation must require a followed contour without changing the draft');
    Contour['value'] := 'pairs';
    Returns['value'] := 'auto';
  end;

  procedure CheckPinLink(const Cue: TJSObject);
  var
    Peer: TWorkbench;
    Button, Drafts: TJSObject;
  begin
    Peer := TWorkbench(TJSObject(LUnits[LearnUnit])['TStudioLearnWorkbench']).CreateInstance(
      'Create$1', TJSArray.new(nil, nil));
    Button := Element('pin-link');
    Drafts := TJSObject(Peer['FTabDrafts']);
    Peer.BindPinLink;
    Check(Peer['FLinkPins'] = False, 'Different pins start from independent cues by default');
    Fire(Button, 'click');
    Check((Peer['FLinkPins'] = True) and (TJSObject(Drafts['compare'])['linked'] = True),
      'Link playheads saves the preference in this tab');
    Fire(Button, 'click');
    Check((Peer['FLinkPins'] = False) and (TJSObject(Drafts['compare'])['linked'] = False),
      'Independent pin playback can be restored');
    Peer['FResultJobId'] := Cue['job_id'];
    Peer['FResultAudioSlot'] := 'after';
    Peer['FResultPart'] := Cue['part_index'];
    Peer['FResultMasterId'] := '';
    Peer['FLoopStart'] := 1.25;
    Peer['FLoopEnd'] := 3.75;
    Check(not Peer.ActiveComparePin(Cue), 'A matching take alone cannot confirm a pin');
    Peer['FConfirmedPin'] := Cue;
    Check(Peer.ActiveComparePin(Cue), 'A confirmed pin follows the exact generated loop');
    Peer['FResultAudioSlot'] := 'orig';
    Check(not Peer.ActiveComparePin(Cue), 'A source clock cannot shift the generated take');
    Peer['FResultAudioSlot'] := 'after';
    Peer['FLoopEnd'] := 3.75 - 1 / 48000;
    Check(not Peer.ActiveComparePin(Cue), 'A one-frame loop edit detaches the playheads');
    Peer['FLoopEnd'] := 3.75;
    Peer['FResultPart'] := 6;
    Check(not Peer.ActiveComparePin(Cue), 'A different stem cannot drive the pin');
    Peer['FResultPart'] := Cue['part_index'];
    Peer['FResultMasterId'] := 'new-master';
    Check(not Peer.ActiveComparePin(Cue), 'A different master cannot drive the pin');
  end;

  procedure CheckPinStorage(const Panel: TWorkbench; const Cue: TJSObject);
  var
    First, Next: TWorkbench;
    Storage, Values, A, B, Saved: TJSObject;
    Original: JSValue;

    function FreshTab: TWorkbench;
    begin
      Result := TWorkbench(TJSObject(LUnits[LearnUnit])['TStudioLearnWorkbench']).CreateInstance(
        'Create$1', TJSArray.new(nil, nil));
      Result['FCollabPanel'] := Panel;
      Result.BindPinLink;
      Result.BindComparePin(0);
      Result.BindComparePin(1);
    end;

  begin
    Element('pin-A');
    Element('pin-B');
    Element('pin-A-clear');
    Element('pin-B-clear');
    Original := LContext['sessionStorage'];
    Values := TJSObject.new;
    Storage := TJSObject.new;
    Storage['setItem'] := procedure(Key, Value: String)
      begin Values[Key] := Value end;
    Storage['getItem'] := function(Key: String): JSValue
      begin Result := Values[Key] end;
    Storage['removeItem'] := procedure(Key: String)
      begin Values[Key] := nil end;
    LContext['sessionStorage'] := Storage;
    try
      First := FreshTab;
      Fire(TJSObject(LElements['pin-link']), 'click');
      A := Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue));
      B := Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue));
      B['job_id'] := 'take-b';
      First['FSourcePosition'] := 2.625;
      First['FParentPosition'] := 4.25;
      First.StoreComparePin(0, A);
      First['FSourcePosition'] := 1.5;
      First['FParentPosition'] := 3.25;
      First.StoreComparePin(1, B);
      First['FResultJobId'] := 'take-a';
      First['FSourcePosition'] := 5.75;
      First['FParentPosition'] := 7.875;
      First.RememberReferenceClocks;
      Next := FreshTab;
      Check(Next['FLinkPins'] = True, 'Reload retains the link preference');
      Saved := TJSObject(TJSArray(Next['FComparePins'])[0]);
      Check(Panel.AuditionMatches(Saved, Cue) and (Next.CompareFrame(Saved) = 60000),
        'Reload preserves the cue while reference clocks change');
      Check((TJSArray(Next['FPinSource'])[0] = 5.75) and (TJSArray(Next['FPinParent'])[0] = 7.875),
        'Reload restores the updated source and parent positions');
      Check((TJSArray(Next['FPinSource'])[1] = 1.5) and (TJSArray(Next['FPinParent'])[1] = 3.25),
        'Reference positions stay with their take');
      Check(not Next.ActiveComparePin(Saved), 'Storage alone cannot authorize playback');
      Next.StoreComparePin(0, nil);
      Next := FreshTab;
      Check(isNull(TJSArray(Next['FComparePins'])[0]) and
        (TJSObject(TJSArray(Next['FComparePins'])[1])['job_id'] = 'take-b'),
        'Removing A keeps B across another reload');
    finally
      LContext['sessionStorage'] := Original;
    end;
  end;

  procedure CheckSharedAudition;
  var
    Panel: TWorkbench;
    Job, Cue, Master, Altered, Asset: TJSObject;
    Hash, RequestHash, Tag, Fragment: String;
    procedure RejectLink(const Key: String; const Value: JSValue);
    var
      Invalid: TJSObject;
    begin
      Invalid := TJSObject(TJSJSON.parse(TJSJSON.stringify(Cue)));
      Invalid[Key] := Value;
      Check(Panel.ParseAuditionFragment(Panel.AuditionFragment(Invalid)) = nil, 'Reject malformed listening link ' + Key);
    end;
    procedure Reject(APart: Integer; AStart, AEnd: Double; const ATag, AReason: String);
    var
      Failed: Boolean;
    begin
      Failed := False;
      try
        Panel.AuditionSummary(Job, nil, 'take-a', '', 'Which attack?', ATag, APart, AStart, AEnd);
      except
        { The staged browser program runs in its own VM with its own
          SysUtils.Exception class. The success paths exercise the same code. }
        Failed := True;
      end;
      Check(Failed, AReason);
    end;
  begin
    Panel := TWorkbench(TJSObject(LUnits['pythian.studio.collab'])['TStudioCollabPanel']).CreateInstance(
      'Create$1', TJSArray.new(nil, nil, nil));
    Hash := StringOfChar('a', 64);
    RequestHash := StringOfChar('b', 64);
    Tag := '"' + Hash + '"';
    Job := TJSObject(TJSJSON.parse('{"job_id":"take-a","status":"completed","results":{' +
      '"before":{"job_id":"parent"},"outputs":[{"sample_rate":48000,"frame_count":480000}],' +
      '"parts":[{"part_index":0,"sample_rate":48000,"frame_count":480000}]}}'));
    Job['request_sha256'] := RequestHash;
    Asset := TJSObject(TJSArray(TJSObject(Job['results'])['parts'])[0]);
    Asset['wav_sha256'] := Hash;
    TJSObject(TJSArray(TJSObject(Job['results'])['outputs'])[0])['wav_sha256'] := RequestHash;
    TJSObject(TJSObject(Job['results'])['before'])['wav_sha256'] := Hash;
    TJSObject(Job['results'])['original_reference'] := Asset;
    Check(Panel.CheckedReference(Job, 'take-a', 'take-a', Tag, 7) = Asset, 'Verified original reference');
    Check(Panel.CheckedReference(Job, 'take-a', 'parent', Tag, 6) <> nil, 'Verified parent mix');
    Check(Panel.CheckedReference(Job, 'take-a', 'other', Tag, 6) = nil, 'Wrong parent even with identical audio');
    Check(Panel.CheckedReference(Job, 'take-a', 'take-a', Tag, 6) = nil, 'A child cannot stand in for the parent');
    Check(Panel.CheckedReference(Job, 'take-a', 'parent', '"' + RequestHash + '"', 6) = nil, 'Parent audio changed');
    Check(Panel.CheckedReference(Job, 'take-a', 'take-a', 'W/' + Tag, 7) = nil, 'Source needs a strong identity');
    Check(Panel.CheckedReference(Job, 'take-b', 'parent', Tag, 6) = nil, 'Older request cannot switch the new take');
    Cue := Panel.AuditionSummary(Job, nil, 'take-a', '', ' Is the bass late? ', Tag, 0, 1.25, 3.75);
    Check(LApp.CompareFrame(Cue) = 60000, 'Pin a loop at its exact first frame');
    CheckPinLink(Cue);
    CheckPinStorage(Panel, Cue);
    Altered := TJSObject(TJSJSON.parse(TJSJSON.stringify(Cue)));
    Altered['sample_rate'] := 44100;
    Altered['start_frame'] := 88200;
    Altered['end_frame'] := 132300;
    Check(LApp.LinkedFrame(Cue, Altered, 1.75) = 110250,
      'Linked comparison keeps elapsed time across different cues and sample rates');
    Check(LApp.LinkedFrame(Altered, Cue, 2.5) = 84000, 'Return on the original clock');
    Check(LApp.LinkedFrame(Cue, Altered, 2.25) = -1, 'Exact end of second loop falls back to its cue');
    Check(LApp.LinkedFrame(Cue, Altered, 1.20) = -1, 'Outside first loop cannot move second cue');
    Check((Cue['start_frame'] = 60000) and (Altered['start_frame'] = 88200) and
      isUndefined(Altered['resume_frame']), 'Linked seek leaves both pin identities intact');
    Altered := Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue));
    Altered['pin_frame'] := 60001;
    Check(LApp.CompareFrame(Altered) = -1, 'A bookmark cannot displace a loop start');
    Check((Cue['start_frame'] = 60000) and (Cue['end_frame'] = 180000) and (Cue['part'] = 'Bass') and
      (Cue['question'] = 'Is the bass late?') and (Cue['parent_job_id'] = 'parent') and
      (Cue['request_sha256'] = RequestHash) and (Cue['wav_sha256'] = Hash), 'Exact bass, question, ancestry and half-open frame range');
    Altered := TJSObject(TJSJSON.parse(TJSJSON.stringify(Cue)));
    Check(Panel.AuditionMatches(Altered, Cue), 'Durable audition round trip');
    Fragment := Panel.AuditionFragment(Cue);
    Check((Copy(Fragment, 1, 8) = '#listen=') and (Pos('?', Fragment) = 0) and
      Panel.AuditionMatches(Panel.ParseAuditionFragment(Fragment), Cue), 'Private fragment preserves the exact review');
    Check(Panel.ParseAuditionFragment('#other') = nil, 'Ignore unrelated anchors');
    Check(Panel.ParseAuditionFragment('#listen=%E0%A4%A') = nil, 'Reject truncated URI');
    Check(Panel.ParseAuditionFragment('#listen=%7B') = nil, 'Reject truncated JSON');
    Check(Panel.ParseAuditionFragment('#listen=null') = nil, 'Reject missing record');
    Check(Panel.ParseAuditionFragment('#listen=[]') = nil, 'Reject array');
    Check(Panel.ParseAuditionFragment('#listen=' + StringOfChar('x', 8192)) = nil, 'Bound link length');
    RejectLink('sample_rate', 0);
    RejectLink('start_frame', -1);
    RejectLink('start_frame', 1.5);
    RejectLink('end_frame', 60000);
    RejectLink('end_frame', 480001);
    RejectLink('frame_count', '480000');
    RejectLink('question', StringOfChar('z', 241));
    RejectLink('part_index', 7);
    RejectLink('master_id', 'master');
    RejectLink('job_id', '../bad');
    RejectLink('wav_sha256', 'changed');
    RejectLink('request_sha256', '');
    RejectLink('format', 'future');
    Cue['question'] := 'G♯ & bass / 5% + #2? <strong>keep</strong>';
    Check(Panel.AuditionMatches(Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue)), Cue),
      'Question round trips as literal text including URI punctuation');
    Cue['question'] := 'Is the bass late?';
    Altered['end_frame'] := 180001;
    Check(not Panel.AuditionMatches(Altered, Cue), 'Reject one changed frame');
    Altered['end_frame'] := 180000;
    Altered['request_sha256'] := Hash;
    Check(not Panel.AuditionMatches(Altered, Cue), 'Reject new lineage even when the sound matches');
    Reject(7, -1, -1, Tag, 'Never share source through a generated review');
    Reject(3, -1, -1, Tag, 'Missing stem must not fall back to mix');
    Reject(0, 1, -1, Tag, 'Incomplete loop');
    Reject(0, 5, 4, Tag, 'Inverted loop');
    Reject(0, 1, 10.01, Tag, 'Range outside the WAV');
    Reject(0, 1, 2, '"stale"', 'Stale WAV response');
    Job['status'] := 'running';
    Reject(0, 1, 2, Tag, 'Exclude progressive preview');
    Job['status'] := 'completed';
    Cue := Panel.AuditionSummary(Job, nil, 'take-a', '', 'How is the mix?', '"' + RequestHash + '"', 6, -1, -1);
    Check((Cue['start_frame'] = 0) and (Cue['end_frame'] = 480000) and (Cue['part'] = 'Full mix'), 'Whole mix includes tails');
    Master := TJSObject(TJSJSON.parse('{"job_id":"take-a","masters":[{"master_id":"bright","sample_rate":44100,"frame_count":441000}]}'));
    TJSObject(TJSArray(Master['masters'])[0])['wav_sha256'] := Hash;
    Altered := Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue));
    Altered['pin_frame'] := 479999;
    Check(LApp.CompareFrame(Panel.ParseAuditionFragment(Panel.AuditionFragment(Altered))) = 479999,
      'Exact whole take bookmark survives tab storage');
    Altered['pin_frame'] := 480000;
    Check(LApp.CompareFrame(Altered) = -1, 'Do not cue past the final sample');
    Altered['pin_frame'] := '100';
    Check(LApp.CompareFrame(Altered) = -1, 'Reject an invalid saved bookmark type');
    Altered['pin_frame'] := 5.5;
    Check(LApp.CompareFrame(Altered) = -1, 'Do not round invalid bookmarks');
    Check(LApp.LinkedFrame(Cue, Altered, 1.75) = -1, 'Malformed bookmark cannot carry a playhead');
    Cue := Panel.AuditionSummary(Job, Master, 'take-a', 'bright', 'Too bright?', Tag, 6, 1, 3);
    Check((Cue['master_id'] = 'bright') and (Cue['start_frame'] = 44100) and (Cue['end_frame'] = 132300),
      'Master clock and version override the current default mix');
    Check(Panel.AuditionMatches(Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue)), Cue), 'Master link keeps its own clock');
    Cue := Panel.AuditionSummary(Job, nil, 'take-a', '', 'Last attack?', Tag, 0, 479999 / 48000, 10);
    Check((Cue['start_frame'] = 479999) and (Cue['end_frame'] = 480000) and
      Panel.AuditionMatches(Panel.ParseAuditionFragment(Panel.AuditionFragment(Cue)), Cue), 'Final frame retained by link');
  end;

  procedure CheckMixerAssets(const Mixer: TWorkbench);
  var
    History, Job, Saved, Asset, Mix, Buffer: TJSObject;
    Plan, Hash, Tag: String;
  begin
    Plan := StringOfChar('b', 64);
    Hash := StringOfChar('a', 64);
    Tag := '"' + Hash + '"';
    History := TJSObject(TJSJSON.parse('{"job_id":"a","sample_rate":48000,"music_frames":46000,' +
      '"parts":[{"index":0,"wav_bytes":192044}]}'));
    Job := TJSObject(TJSJSON.parse('{"job_id":"a","status":"completed","results":{}}'));
    Saved := TJSObject(Job['results']);
    Asset := TJSObject(TJSJSON.parse('{"sample_rate":48000,"frame_count":48000,"channels":2,"part_index":0,"wav_bytes":192044}'));
    Asset['wav_sha256'] := Hash;
    Mix := TJSObject(TJSJSON.parse(TJSJSON.stringify(Asset)));
    Mix['wav_sha256'] := StringOfChar('c', 64);
    History['plan_sha256'] := Plan;
    Saved['plan_sha256'] := Plan;
    Saved['parts'] := TJSArray.new(Asset);
    Saved['outputs'] := TJSArray.new(Mix);
    Check(Mixer.MixerAsset(Job, History, 0) = Asset, 'Stem and saved mix share the complete render clock');
    Check(Mixer.MixerAsset(Job, History, 1) = nil, 'Missing part cannot be used');
    Asset['part_index'] := 3;
    Check(Mixer.MixerAsset(Job, History, 0) = nil, 'Reject a different instrument at the same index');
    Asset['part_index'] := 0;
    Asset['frame_count'] := 47999;
    Check((Mixer.MixerAsset(Job, History, 0) = nil) and (Mixer.MixerAsset(Job, History, 6) = Mix),
      'One missing source frame prevents a stem set but permits the saved mix');
    Asset['frame_count'] := 48000;
    Saved['plan_sha256'] := Hash;
    Check(Mixer.MixerAsset(Job, History, 6) = nil, 'A different plan cannot supply the fallback mix');
    Saved['plan_sha256'] := Plan;
    History['job_id'] := 'b';
    Check(Mixer.MixerAsset(Job, History, 0) = nil, 'Reject stale mixer history');
    Buffer := TJSObject(TJSJSON.parse('{"length":44100,"sampleRate":44100,"numberOfChannels":2}'));
    Check(Mixer.MixerBufferMatches(Asset, Tag, Buffer), 'Allow a resampled device buffer');
    Check(not Mixer.MixerBufferMatches(Asset, '"' + Plan + '"', Buffer), 'Reject wrong WAV at the same duration');
    Check(not Mixer.MixerBufferMatches(Asset, 'W/' + Tag, Buffer), 'Reject weak WAV tag');
    Buffer['length'] := 44098;
    Check(not Mixer.MixerBufferMatches(Asset, Tag, Buffer), 'Reject a short decode');
    Buffer['length'] := 44101;
    Check(Mixer.MixerBufferMatches(Asset, Tag, Buffer), 'Allow one output frame of device rounding');
    Buffer['numberOfChannels'] := 1;
    Check(not Mixer.MixerBufferMatches(Asset, Tag, Buffer), 'Reject a missing stereo channel');
  end;

  procedure CheckMixerLoop;
  var
    LMixer: TWorkbench;
    LRange, LSeek, LCtx, LCompare, LTrack, LNode, LParam, LState, LPart: TJSObject;
    K: Integer;
    LMemory, LToggle: TJSObject;
    LTarget: Double;
  begin
    LContext['addEventListener'] := @Ignore;
    Element('mixer-loop');
    Element('btn-mixer-loop-clear');
    LCompare := Element('btn-mixer-compare');
    Element('mixer-tip');
    LRange := Element('mixer-loop-range');
    LSeek := Element('mixer-seek');
    Element('mixer-seek-time');
    LMixer := TWorkbench(TJSObject(LUnits['pythian.studio.inpaint'])['TStudioInpaintWorkbench']).CreateInstance(
      'Create$1', TJSArray.new(nil, nil, nil, nil));
    CheckMixerAssets(LMixer);
    LApp['FInpaintStudio'] := LMixer;
    LApp.SetPlaybackJob('mixer');
    LMixer['FJobId'] := 'mixer';
    LMixer['FVisible'] := True;
    LMixer.SetMixerView(True, 0.0);
    LApp['FLoopStart'] := 11.4736;
    LApp['FLoopEnd'] := 17.2104;
    LApp.SyncPhraseLoop;
    Check(LMixer.MixerLoopActive and (LMixer['FPlayOffsetSec'] = 11.4736), 'Mixer cues the dock loop');
    Check(LRange['textContent'] = 'Loop 00:11.5 – 00:17.2', 'Same time rounding as the player');
    LSeek['value'] := '500';
    Fire(LSeek, 'change');
    Check(Abs(Double(LMixer['FPlayOffsetSec']) - 14.342) < 0.000001, 'Scrub within a loop');
    LCtx := TJSObject.new;
    LCtx['currentTime'] := 12.0;
    LMixer['FAudioCtx'] := LCtx;
    LMixer['FIsPlaying'] := True;
    LMixer['FPlayStartedCtxTime'] := 0.0;
    Check(Abs(LMixer.PlayingMixerTime('mixer') - 14.8684) < 0.000001, 'Two wraps retain the overshoot');
    Check(LMixer.PlayingMixerTime('other') < 0, 'Return only a matching preview clock');
    Check(Boolean(LCompare['disabled']), 'Comparison waits for a loaded stem with an edit');
    LTrack := TJSObject(TJSArray(LMixer['FTracks'])[1]);
    LTrack['Loaded'] := True;
    LTrack['Gain'] := 0.5;
    LTrack['TakeGain'] := 0.75;
    LMixer['FStemsLoadedCount'] := 1;
    LMixer['FBufferPending'] := True;
    LMixer.SetMixerView(True, 0);
    Check(Boolean(LCompare['disabled']) and (LMixer.MixerSettings = nil), 'Loading one track is not a playable saved balance');
    LMixer['FBufferPending'] := False;
    LMixer['FStemsLoadedCount'] := 6;
    LMixer['FData'] := TJSObject(TJSJSON.parse('{"job_id":"mixer","plan_sha256":"' + StringOfChar('a',64) + '"}'));
    for K := 0 to 5 do
    begin
      LPart := TJSObject(TJSArray(LMixer['FTracks'])[K]);
      LPart['Tag'] := '"' + StringOfChar('b',63) + IntToStr(K) + '"';
      LPart['Loaded'] := True;
    end;
    LNode := TJSObject.new;
    LParam := TJSObject.new;
    LParam['setTargetAtTime'] := procedure(AValue, ATime, ATau: Double)
      begin LTarget := AValue end;
    LNode['gain'] := LParam;
    TJSArray(LMixer['FGainNodes'])[1] := LNode;
    LMixer.SetMixerView(True, 0);
    Check(not Boolean(LCompare['disabled']), 'A loaded edit can be compared');
    Fire(LCompare, 'click');
    Check((LTarget = 0.75) and (LTrack['Gain'] = 0.5) and (LCompare['textContent'] = 'Hear my levels'),
      'Original fader comparison keeps the edited level');
    Check(Abs(LMixer.PlayingMixerTime('mixer') - 14.8684) < 0.000001, 'Comparison leaves the running clock alone');
    Fire(LCompare, 'click');
    Check(LTarget = 0.5, 'Return to the edited level');
    LTrack['Muted'] := True;
    Fire(LCompare, 'click');
    Check((LTarget = 0) and (LTrack['Gain'] = 0.5), 'Muted parts stay silent during comparison');
    LMixer['FIsPlaying'] := False;
    LPart['Solo'] := True;
    LMemory := TJSObject.new;
    LContext['localStorage'] := LMemory;
    LToggle := Element('mixer-remember');
    LMemory['getItem'] := function(const Key: String): JSValue begin Result := nil end;
    LMixer.RecallMixer;
    Check(not Boolean(LToggle['disabled']) and not Boolean(LToggle['checked']), 'Null on first use must allow opt-in');
    LMemory['getItem'] := function(const Key: String): JSValue begin Result := '{broken' end;
    LMixer.RecallMixer;
    Check(not Boolean(LToggle['disabled']) and not Boolean(LToggle['checked']), 'Ignore invalid saved JSON without disabling opt-in');
    LState := LMixer.MixerSettings;
    Check((LState <> nil) and (TJSArray(LState['parts']).length = 6), 'Save all six channels after load');
    LMixer.ResetMixer;
    Check((LTrack['Gain'] = 0.75) and not Boolean(LTrack['Muted']) and not Boolean(LPart['Solo']), 'Reset restores the take level');
    Check(LMixer.ApplyMixerSettings(LState) and Boolean(LTrack['Muted']) and Boolean(LPart['Solo']) and
      (LTrack['Gain'] = 0.5) and not Boolean(LMixer['FCompareLevels']), 'Recall level, mute and solo without transient compare');
    Check((LMixer.MixerCue('mixer') >= 0) and (LMixer.MixerCue('other') < 0), 'Paused cue belongs only to this take');
    LMixer.ResetMixer;
    LState['job'] := 'other';
    Check(not LMixer.ApplyMixerSettings(LState), 'Reject another take');
    LState['job'] := 'mixer';
    LState['plan'] := StringOfChar('e',64);
    Check(not LMixer.ApplyMixerSettings(LState), 'Reject a changed plan');
    LState['plan'] := StringOfChar('a',64);
    LPart := TJSObject(TJSArray(LState['parts'])[5]);
    LPart['gain'] := 126;
    Check(not LMixer.ApplyMixerSettings(LState) and (LTrack['Gain'] = 0.75), 'No partial apply for a corrupt final fader');
    LPart['gain'] := 100;
    LPart['tag'] := '"' + StringOfChar('f',64) + '"';
    Check(not LMixer.ApplyMixerSettings(LState) and not Boolean(LTrack['Muted']), 'No partial apply after a stem changes');
    LTrack['Gain'] := 0.5;
    LApp.ClearPhraseLoop;
    Check(not LMixer.MixerLoopActive, 'Clear from either transport');
    LSeek['value'] := '500';
    Fire(LSeek, 'change');
    Check(LMixer['FPlayOffsetSec'] = 16, 'Free scrub covers the entire take again');
    LMixer['FDecodedDuration'] := 35.375;
    LSeek['value'] := '960';
    Fire(LSeek, 'change');
    Check(Abs(Double(LMixer['FPlayOffsetSec']) - 33.96) < 0.00001, 'Mixer seek includes the release tail');
    LApp['FLoopStart'] := 32.125;
    LApp['FLoopEnd'] := 35.375;
    LApp.SyncPhraseLoop;
    Check(LMixer.MixerLoopActive, 'Tail-only range stays available to Web Audio');
    LMixer.SetMixerView(False, -1);
    Check((LMixer.TransportDuration = 32) and (Double(LMixer['FPlayOffsetSec']) <= 32), 'Inpaint retains its independent score duration');
    LMixer.SetMixerView(True, 33.75);
    Check((LMixer.TransportDuration = 35.375) and (LMixer['FPlayOffsetSec'] = 33.75), 'Return to the real audio clock');
    LMixer['FIsPlaying'] := True;
    LMixer['FPlayStartedCtxTime'] := 11.5;
    LMixer.PauseAudio;
    Check((LMixer.MixerCue('mixer') = 34.25) and (LMixer['FPlayOffsetSec'] = 34.25),
      'Pausing on a release must retain its position beyond the last written bar');
    LApp['FLoopStart'] := 1;
    LApp['FLoopEnd'] := 3;
    LApp.SyncPhraseLoop;
    LMixer.SetMixerView(False, -1);
    Check((LMixer['FCompareLevels'] = False) and (LTrack['Gain'] = 0.5), 'Comparison ends before Guided Inpaint');
    Check(not LMixer.MixerLoopActive and (LMixer['FSelStartSec'] = 0) and
      (LMixer['FSelEndSec'] = 8), 'Keep the edit selection independent');
    LMixer.SetMixerView(True, 0.0);
    LApp.SetPlaybackJob('other');
    Check(not LMixer.MixerLoopActive, 'A take switch releases the previous loop');
    LApp['FInpaintStudio'] := nil;
  end;

  procedure CheckGrooveRows;
  var
    LCreated: TJSArray;
    LFactory: JSValue;
    LXRay, LScore, LBar, LImpl: TJSObject;
    LDraw: TJSFunction;

    function ShowsExample: Boolean;
    var
      I: Integer;
    begin
      for I := 0 to LCreated.Length - 1 do
        if TJSObject(LCreated[I])['textContent'] = 'Source example · 01:00.0–01:03.2 · aaaaaaaa' then Exit(True);
      Result := False;
    end;

    function Step(const AName: String): TJSObject;
    var
      I: Integer;
    begin
      for I := 0 to LCreated.Length - 1 do
      begin
        Result := TJSObject(LCreated[I]);
        if isString(Result['aria-label']) and
           (Pos(AName + ',', String(Result['aria-label'])) = 1) then Exit;
      end;
      Result := nil;
    end;

    procedure Draw;
    begin
      LCreated := TJSArray.new;
      LDraw.call(LImpl, Element(''), LXRay, LScore, LBar, 0);
    end;

  begin
    LImpl := TJSObject(TJSObject(LUnits[LearnUnit])['$impl']);
    LDraw := TJSFunction(LImpl['DrawGrooveComparison']);
    LXRay := TJSObject(TJSJSON.parse('{"learned_style":{"production_corpus":{"drum_patterns":[' +
      '{"bar_source_v1":{"source_id":"' + StringOfChar('a', 64) +
      '","first_frame":2880000,"end_frame":3033600,"sample_rate":48000},' +
      '"kit_unknown":true,"unknown_steps":16,"bass_steps":[92,210,78,71,0,0,0,0],"bass_carry_mask":4,"bass_optional_mask":8}]}}}'));
    LBar := TJSObject(TJSJSON.parse('{"groove_pattern_index":0,"groove_pattern":"gp_core_0"}'));
    LScore := TJSObject(TJSJSON.parse('{"total_cells":8,"drum_step_masks":[[0,0,0]],' +
      '"bass_step_masks":[[1,6]],"chord_step_masks":[[2,4]]}'));
    LFactory := LDocument['createElement'];
    try
      LDocument['createElement'] := function: TJSObject
        begin
          Result := Element('');
          LCreated.push(Result);
        end;
      Draw;
      Check(ShowsExample, 'Show the original source range and identifier on its bar');
      Check(Step('Kick step 1')['aria-label'] = 'Kick step 1, drum pattern unknown, rest',
        'Distinguish unknown drum evidence from the performed rest');
      Check(Step('Bass step 1')['aria-label'] = 'Bass step 1, proposed attack, performed attack',
        'Bass attack must use the bass mask');
      Check((Step('Bass step 5')['aria-label'] = 'Bass step 5, unreadable pitch, rest') and
        (Step('Chords step 5')['aria-label'] = 'Chords step 5, unreadable pitch, rest') and
        (Pos('unknown-pitch', String(Step('Bass step 5')['className'])) > 0),
        'Mark unknown pitch independently of the actual pitched rests');
      Check(Step('Bass step 2')['aria-label'] = 'Bass step 2, proposed hold, held',
        'A bass hold can carry velocity');
      Check((Step('Bass step 3')['aria-label'] = 'Bass step 3, proposed attack or hold, held') and
        (Pos('carry-option', String(Step('Bass step 3')['className'])) > 0),
        'Bass uncertainty and the actual choice must both be visible');
      Check((Step('Bass step 4')['aria-label'] =
        'Bass step 4, proposed attack, optional bass due to weak low frequencies, rest') and
        (Pos('rest-option', String(Step('Bass step 4')['className'])) > 0),
        'Show optional source evidence and the performed rest separately');
      LScore['bass_step_masks'] := undefined;
      Draw;
      Check((Step('Bass step 1') = nil) and (Step('Chords step 2') <> nil),
        'Missing bass data must preserve a legacy chord row');
      LScore['bass_step_masks'] := TJSJSON.parse('[[1,6]]');
      LScore['chord_step_masks'] := undefined;
      LBar['groove_pattern_index'] := -1;
      Draw;
      Check(not ShowsExample, 'Do not invent an example when there is no selected groove');
      Check((Step('Chords step 1') = nil) and
        (Step('Bass step 2')['aria-label'] = 'Bass step 2, no proposal, held'),
        'Bass performance can stand alone without chord or source data');
    finally
      LDocument['createElement'] := LFactory;
    end;
  end;

  procedure CheckPhraseControls;
  var
    LRoll: TRoll;
    LScore, LMg, LD, LSwitch: TJSObject;
    procedure CheckRollAttacks;
    var
      Score: TJSObject;
      Entries: TJSArray;
    begin
      Score := TJSObject(TJSJSON.parse('{"bar_frames":[0,48000],"sample_rate":48000,"performed":[' +
        '{"start_frame":0,"frame_count":48000,"notes":[' +
        '{"role":1,"attack":true,"midi":64,"vel":101,"velocity_percent":58,"attack_offset_frames":720},' +
        '{"role":1,"attack":true,"midi":60,"vel":99,"velocity_percent":58},' +
        '{"role":2,"attack":false,"midi":71,"vel":100,"velocity_percent":90},' +
        '{"role":0,"attack":true,"midi":40,"vel":90}],' +
        '"drums":[{"drum":0,"midi":36,"vel":100,"velocity_percent":109,"attack_offset_frames":240}]}]}'));
      Check((LRoll.JobAttackMap(nil) = '') and (LRoll.JobAttackMap(TJSObject.new) = ''),
        'Missing performance must hide the Stage score');
      Check((Pos('M5 125v30', LRoll.JobAttackMap(Score)) > 0) and
        (Pos('M15 52v16', LRoll.JobAttackMap(Score)) > 0) and
        (Pos('M1 52v16', LRoll.JobAttackMap(Score)) > 0),
        'Stage overview must place the kick and staggered chord attacks on the performed clock');
      Entries := LRoll.JobRollAttacks(Score, 6);
      Check((Entries.length = 3) and (Pos('C4', String(TJSObject(Entries[0])['label'])) > 0) and
        (Double(TJSObject(Entries[1])['sec']) = 0.005) and
        (Double(TJSObject(Entries[2])['sec']) = 0.015), 'Strum order, held notes or drum timing');
      Check((LRoll.JobRollTapRow(260, 12) < 0) and
        (Abs(LRoll.JobRollTapRow(260, 20 + 24.5 * 180 / 49) - Double(TJSObject(Entries[0])['row'])) < 0.001) and
        (LRoll.JobRollTapRow(260, 244) = Double(TJSObject(Entries[1])['row'])),
        'Canvas header, middle C or kick row disagrees with the inspected attack');
      Entries := LRoll.JobRollAttacks(Score, 1);
      Check((Entries.length = 2) and (Pos('101', String(TJSObject(Entries[1])['strength'])) > 0) and
        (Pos('58%', String(TJSObject(Entries[1])['strength'])) > 0), 'Missing chord expression');
      Check((LRoll.JobRollAttacks(Score, 3).length = 1) and
        (LRoll.JobRollAttacks(Score, 0).length = 0), 'Solo included another part or assumed a missing velocity scale');
      Score['cells'] := Score['performed'];
      Score['performed'] := nil;
      Check((LRoll.JobRollAttacks(Score, 6).length = 0) and
        (LRoll.JobRollAttacks(nil, 6).length = 0), 'A planned note cannot prove a performed accent');
    end;

    procedure CheckBackingReadout;
    var
      Previous: JSValue;
      Row, Vote: TJSObject;
      Output: String;
    begin
      Previous := LApp['FActiveXRay'];
      try
        Row := TJSObject(TJSJSON.parse('{"motif_slot":0,"role":"phr_learned_var","density":"cd_lyrical_hook",' +
          '"start_bar":0,"end_bar":1,"input_groove_a":4,"input_groove_b":2,' +
          '"backing_preferences_v1":[{"slot":0,"example":0,"first_matches":3,"second_matches":5,"before":129,"weight":72}]}'));
        Vote := TJSObject(TJSArray(Row['backing_preferences_v1'])[0]);
        LApp['FActiveXRay'] := TJSJSON.parse('{"production_graph":{"bars":[{"groove_pattern_index":4},{"groove_pattern_index":2}]},' +
          '"learned_style":{"motif_bank":{"motifs":[{"examples":[{"backing_v1":{"known":65535}}]}]}}}');
        Output := LApp.ThemeSummary(Row);
        Check((Pos('Lead and groove', Output) > 0) and (Pos('3 / 8', Output) > 0) and
          (Pos('5 / 8', Output) > 0) and (Pos('fell (129 → 72)', Output) > 0),
          'Two-bar explanation must allow a lower relative weight');
        Vote['weight'] := 180;
        Check(Pos('rose (129 → 180)', LApp.ThemeSummary(Row)) > 0, 'Show increased support');
        Row['input_groove_b'] := 3;
        Check(Pos('groove changed', LApp.ThemeSummary(Row)) > 0, 'Do not present earlier choices as the final plan');
        Row['input_groove_b'] := 2;
        Row['role'] := 'phr_native_follow';
        Check(LApp.ThemeSummary(Row) = '', 'A native phrase with a slot is not a learned choice');
        Row['role'] := 'phr_learned_motif';
        Vote['second_matches'] := 9;
        Check(LApp.ThemeSummary(Row) = '', 'Reject an impossible match count');
        Vote['second_matches'] := 4;
        Vote['example'] := 1;
        Check(LApp.ThemeSummary(Row) = '', 'Never use a missing occurrence');
      finally
        LApp['FActiveXRay'] := Previous;
      end;
    end;

    procedure CheckOpeningFigure;
    var
      LPhrase, LOpening, LHost, LStep, LFigureChoice, LLegacy, LHook,
        LReturnsControl, LReturnBar, X, Scope, WriteObj, Edit: TJSObject;
      Prior, PriorJob, PriorOnline: JSValue;
      LSteps: TJSArray;
      I: Integer;
      LMarkup: String;
    begin
      LHost := Element('xray-opening');
      LFigureChoice := Element('style-gen-figure');
      LFigureChoice['checked'] := False;
      LPhrase := TJSObject(TJSJSON.parse('{"opening":{"figure_candidates":4,' +
        '"figure_selected":true,"phrase_end_step":15,"split_step":8,"steps":[]}}'));
      LOpening := TJSObject(LPhrase['opening']);
      LOpening['require_figure'] := True;
      LSteps := TJSArray(LOpening['steps']);
      for I := 0 to 14 do
      begin
        LStep := TJSObject.new;
        if (I mod 8) in [0, 1, 2, 6] then
        begin
          LStep['action'] := 1;
          LStep['figure_attack'] := True;
          LStep['source_band_accent'] := (I mod 8) = 0;
        end
        else LStep['action'] := 0;
        LSteps.push(LStep);
      end;
      LApp.ShowOpening(LPhrase);
      LMarkup := String(LHost['innerHTML']);
      Check(LFigureChoice['checked'] = False,
        'Inspecting a required figure keeps an unchecked Styles draft');
      Check((Pos('Required repeated rhythm', LMarkup) > 0) and (Pos('>Repeat<', LMarkup) > 0),
        'Inspection distinguishes a required repeated rhythm');
      Check(
        (Length(TJSString(LMarkup).match(TJSRegExp.new('aria-label="Repeated lead with source bass and drums"', 'g'))) = 2) and
        (Length(TJSString(LMarkup).match(TJSRegExp.new('aria-label="Repeated lead"', 'g'))) = 6),
        'Mark both source accents separately from the other repeated attacks');
      LFigureChoice['checked'] := True;
      LApp.ShowOpening(LPhrase);
      Check(LFigureChoice['checked'] = True,
        'Inspecting a required figure keeps a checked Styles draft');
      JSDelete(LOpening, 'require_figure');
      LOpening['figure_selected'] := False;
      LApp.ShowOpening(LPhrase);
      LMarkup := String(LHost['innerHTML']);
      Check((LFigureChoice['checked'] = True) and (Pos('>Repeat<', LMarkup) = 0) and
        (Pos('Required repeated rhythm', LMarkup) = 0) and
        (Pos('left the rhythm free', LMarkup) > 0),
        'Inspecting a suggested reading keeps a checked draft and omits the required status');
      LFigureChoice['checked'] := False;
      LApp.ShowOpening(LPhrase);
      Check(LFigureChoice['checked'] = False,
        'Inspecting a suggested reading keeps an unchecked Styles draft');
      LLegacy := TJSObject(TJSJSON.parse('{"opening":{"steps":[{"action":1}]}}'));
      LFigureChoice['checked'] := True;
      LApp.ShowOpening(LLegacy);
      LMarkup := String(LHost['innerHTML']);
      Check((LFigureChoice['checked'] = True) and (Pos('Repeated rhythm', LMarkup) = 0) and
        (Pos('>Repeat<', LMarkup) = 0),
        'Inspecting a legacy opening keeps a checked draft and invents no figure evidence');
      LFigureChoice['checked'] := False;
      LApp.ShowOpening(LLegacy);
      Check(LFigureChoice['checked'] = False,
        'Inspecting a legacy opening keeps an unchecked Styles draft');

      LPhrase := TJSObject(TJSJSON.parse('{"opening":{"steps":[{"action":1}],' +
        '"develop_answer":true,"backed_answers":0,"exchange_candidates":1,' +
        '"candidate_count":4,"exchange_selected":true,"exchange_groups":1},"phrases":[' +
        '{"hook_comparison":{"planned_steps":[0,2],"played_steps":[0,2],' +
        '"head":{"start_step":0,"end_step":3,"source_id":"take-a","first_frame":100,' +
        '"end_frame":400,"sample_rate":100,"reference":[60,-1,64],"performed":[60,-1,64],' +
        '"shared_steps":2,"matching_intervals":1}}},' +
        '{"start_bar":4,"end_bar":5,"plays_hook":true,"hook_answer":{"kind":"backed"},' +
        '"hook_comparison":{"planned_steps":[0,2],"played_steps":[0,2],' +
        '"ending":{"start_step":8,"end_step":11,"source_id":"ending-b-1234567890abcdef","first_frame":500,' +
        '"end_frame":800,"sample_rate":100,"reference":[67,60,67],"performed":[69,62,-1],' +
        '"shared_steps":2,"matching_intervals":0,"compared_intervals":1,' +
        '"strike_groups":[{"step":10,"reference":[67,60],"performed":[69,64]},' +
        '{"step":9,"reference":[60,-1,67],"performed":[60,-1,67]}]}}}]}'));
      TJSArray(LPhrase['phrases']).push(TJSJSON.parse(
        '{"start_bar":6,"end_bar":7,"hook_comparison":{"planned_steps":[12,13,14],' +
        '"played_steps":[12,13,14],"head":{"start_step":12,"end_step":15,' +
        '"reference":[60,-1,67],"performed":[60,-1,67],"shared_steps":2,' +
        '"matching_intervals":0,"compared_intervals":0}}}'));
      LFigureChoice['checked'] := True;
      LApp.ShowOpening(LPhrase);
      LMarkup := String(LHost['innerHTML']);
      Check((LFigureChoice['checked'] = True) and
        (Pos('Return variation', LMarkup) > 0) and
        (Pos('0 compatible measured endings', LMarkup) > 0) and
        (Pos('prioritized the measured guitar exchange', LMarkup) > 0) and
        (Pos('retain the hook or use WFC''s usual variation', LMarkup) > 0) and
        (Pos('varied measured ending', LMarkup) > 0),
        'X-Ray must distinguish exchange priority from backed-ending availability');
      Check((Pos('Opening performance', LMarkup) > 0) and
        (Pos('Return performance · bar 5–6', LMarkup) > 0) and
        (Pos('Planned lead steps 1, 3 · performed attacks 1, 3', LMarkup) > 0),
        'Performance comparison must name the actual bars and distinguish plans from performed attacks');
      Check((Pos('first observed G4 · first played A4', LMarkup) > 0) and
        (Pos('title="ending-b-1234567890abcdef">ending-b…cdef</span> at 5.00–8.00 s', LMarkup) > 0) and
        (Pos('Step 10 · source −7 · played −7 semitones', LMarkup) > 0),
        'Performance comparison must expose first pitches, compact provenance and successive intervals');
      Check((Pos('2 shared pitched steps', LMarkup) > 0) and
        (Pos('0 of 1 compared signed interval matched', LMarkup) > 0) and
        (Pos('1 matching signed interval', LMarkup) > 0) and
        (Pos('data-answer="backed"', LMarkup) > 0),
        'Comparison must retain measured counts and mark a backed return for staging');
      Check((Pos('Step 11 strikes', LMarkup) > 0) and
        (Pos('source G4 → C4 (−7)', LMarkup) > 0) and
        (Pos('played A4 → E4 (−5)', LMarkup) > 0),
        'Review must expose the inner strike that changes the ending direction');
      Check(Pos('source C4 → — → G4 · played C4 → — → G4', LMarkup) > 0,
        'Unavailable or chord strikes must stay unknown and break the signed-change chain');
      Check(Pos('Step 3 · source +4 · played +4 semitones across a shared rest', LMarkup) > 0,
        'A genuine common rest must preserve the native first-attack interval chain');
      Check(Pos('Step 15 · source', LMarkup) = 0,
        'A planned unpitched chord must break rather than bridge the compared interval chain');
      Prior := LApp['FActiveXRay'];
      PriorJob := LApp['FActiveXRayJobId'];
      PriorOnline := LApp['FOnline'];
      try
        X := TJSObject(TJSJSON.parse('{"can_regenerate":true,"job_id":"song","take_seed":2034,' +
          '"sample_rate":48000,"music_frames":723900,"recipe_instruments":["bass","harmony","crunch-guitar"],' +
          '"production_graph":{"bars":[{},{},{},{},{"bar":4,"start_frame":477913,"end_frame":600099},' +
          '{"bar":5,"start_frame":600099,"end_frame":717777}]}}'));
        X['phrase_graph'] := LPhrase;
        X['plan_sha256'] := StringOfChar('a',64);
        TJSObject(TJSArray(LPhrase['phrases'])[1])['phrase'] := 1;
        LApp['FActiveXRay'] := X;
        LApp['FActiveXRayJobId'] := 'song';
        Element('regen-scope');
        Element('regen-parts');
        Element('regen-label');
        LMarkup := LApp.EntryMarkup(TJSObject(TJSJSON.parse(
          '{"total_bars":4,"entry_plan":{"pass":"entry","bass":2,"lead":0,"kit":2}}')),
          TJSObject(TJSJSON.parse('{"sample_rate":48000,"bar_frames":[0,48000,96000,144000],"total_cells":32}')));
        Check((Pos('Bass + Drums · bar 3', LMarkup) > 0) and (Pos('Lead · bar 1', LMarkup) > 0) and
          (Pos('data-first="1" data-last="2"', LMarkup) > 0), 'Group entrances and loop the lead-in on the score clock');
        Check(LApp.SourceActivityMarkup(nil) = '', 'Older takes have no invented source counts');
        LMarkup := LApp.SourceActivityMarkup(TJSObject(TJSJSON.parse(
          '{"source_activity":{"cells":16,"periodic":4,"spectral":7,"unknown":3,"silence":2,' +
          '"bass_with_chord":6,"bass_in_chord":5,"three_voices":4,"windows":2,"kit_windows":1,' +
          '"drum_candidates":8,"kit_eligible_candidates":3}}')));
        Check((Pos('3 unreadable pitch', LMarkup) > 0) and (Pos('2 measured silent', LMarkup) > 0) and
          (Pos('3 of 8 drum candidates', LMarkup) > 0) and (Pos('5 of those steps', LMarkup) > 0),
          'X-Ray separates unreadable pitch, silence, chord overlap and eligible drum proposals');
        Check(LApp.SourceActivityMarkup(TJSObject(TJSJSON.parse(
          '{"source_activity":{"cells":1,"unknown":"<bad>"}}'))) = '', 'Invalid counts stay hidden');
        Element('regen-hook-title');
        Element('regen-seed');
        LApp.ShowOpening(LPhrase);
        LMarkup := String(LHost['innerHTML']);
        Check((Pos('data-hook-edit="1"', LMarkup) > 0) and
          (Pos('data-hook-edit="0"', LMarkup) = 0),
          'Offer a lead edit only for a verified hook on a known clock');
        Check(not LApp.StageHookEdit(1, 'other', StringOfChar('a',64)) and
          not LApp.StageHookEdit(1, 'song', StringOfChar('b',64)),
          'A stale Review button cannot stage another take or plan');
        Check(LApp.StageHookEdit(1, 'song', StringOfChar('a',64)) and LApp.CheckedHookEdit,
          'Stage an edit without submitting a new take');
        Scope := TJSObject(LApp['FHookEdit']);
        Check((Double(Scope['start_frame']) = 477913) and (Double(Scope['end_frame']) = 717777) and
          (Pos('bars 5–6', String(Scope['title'])) > 0) and
          (Pos('2034', String(Scope['title'])) > 0) and
          (Pos('crunch-guitar', String(Scope['title'])) > 0) and
          (LDocument['activeElement'] = LElements['regen-seed']),
          'Selected hook uses exact unequal bar lengths, actual instrument and seed');
        LApp['FOnline'] := True;
        TJSObject(LElements['regen-seed'])['value'] := '9917';
        Element('regen-min-pitch')['value'] := '0';
        Element('regen-max-pitch')['value'] := '127';
        Element('regen-p0')['checked'] := True;
        Element('regen-harmony')['checked'] := True;
        WriteObj := LApp.PassageRequest('test-lead');
        Edit := TJSObject(WriteObj['note_edit']);
        Check((String(WriteObj['parent_job_id']) = 'song') and
          (String(WriteObj['parent_plan_sha256']) = StringOfChar('a',64)) and
          (Double(Edit['start_frame']) = 477913) and (Double(Edit['end_frame']) = 717777) and
          (String(TJSJSON.stringify(Edit['parts'])) = '[false,false,true,false,false,false]') and
          (Edit['seed'] = 9917) and (Edit['harmony'] = False) and (Edit['rhythm'] = False) and
          isUndefined(Edit['controls']), 'Hook edit uses the dedicated lead-only worker request');
        TJSObject(LElements['regen-max-pitch'])['value'] := '68';
        WriteObj := LApp.PassageRequest('test-bounds');
        Edit := TJSObject(WriteObj['note_edit']);
        Check(TJSObject(TJSArray(TJSObject(Edit['controls'])['parts'])[2])['maximum_pitch'] = 68,
          'A scoped lead edit retains user pitch bounds');
        X['passage_edit'] := TJSJSON.parse('{"parent_job_id":"prior","note_edit":{"seed":9917,' +
          '"parts":[false,false,true,false,false,false]},"edit_report":{' +
          '"actual_start_frame":477913,"actual_end_frame":717777}}');
        LApp.ShowOpening(LPhrase);
        LMarkup := String(LHost['innerHTML']);
        Check((Pos('Lead edit · seed 9917', LMarkup) > 0) and
          (Pos('477913–717776 · from prior', LMarkup) > 0),
          'Review distinguishes the edit seed and edited frames from the saved hook plan');
        TJSObject(TJSObject(X['passage_edit'])['edit_report'])['lead_mapping'] := 'played_attacks';
        TJSObject(TJSObject(X['passage_edit'])['edit_report'])['repitched_cells'] := 1;
        LApp.ShowOpening(LPhrase);
        Check(Pos('Played timing and dynamics were kept', String(LHost['innerHTML'])) > 0,
          'The return identifies edits mapped to the actual performance');
        TJSObject(TJSObject(X['passage_edit'])['edit_report'])['lead_mapping'] := 'score_overlay';
        LApp.ShowOpening(LPhrase);
        Check(Pos('rebuilt this lead passage', String(LHost['innerHTML'])) > 0,
          'Review warns when the lead was rebuilt from the score');
        TJSObject(TJSObject(X['passage_edit'])['edit_report'])['actual_end_frame'] := 477913;
        LApp.ShowOpening(LPhrase);
        Check(Pos('Lead edit · seed', String(LHost['innerHTML'])) = 0,
          'An adjacent edit does not claim this return');
        LApp['FActiveXRayJobId'] := 'other';
        Check(not LApp.CheckedHookEdit, 'Changing takes invalidates a staged hook');
        LApp['FActiveXRayJobId'] := 'song';
        TJSObject(TJSArray(TJSObject(X['production_graph'])['bars'])[5])['start_frame'] := 600100;
        Check(not LApp.CheckedHookEdit, 'A broken bar boundary must not expand an edit');
        LApp.ClearHookEdit;
        Check((LApp['FHookEdit'] = nil) and isUndefined(TJSObject(LElements['regen-parts'])['hidden']),
          'Clearing a scope restores the original whole-take controls');
      finally
        LApp['FActiveXRay'] := Prior;
        LApp['FActiveXRayJobId'] := PriorJob;
        LApp['FOnline'] := PriorOnline;
      end;
      LHook := Element('style-gen-hook');
      LReturnsControl := Element('style-gen-returns');
      LReturnBar := Element('style-gen-bar');
      Check(LApp.StageOpeningReturn('5', True) and
        (LHook['checked'] = True) and (LReturnsControl['value'] = 'vary-pin') and
        (LReturnBar['value'] = '5') and (LReturnBar['disabled'] = False),
        'Clicking a backed return must stage answer variation at its actual bar');
      Check(LApp.StageOpeningReturn('7', False) and
        (LReturnsControl['value'] = 'pin') and (LReturnBar['value'] = '7'),
        'An unchanged return must retain the existing pinned mode');
      Check(LApp.StageOpeningReturn('0', True) and
        (LReturnsControl['value'] = 'auto') and (LReturnBar['disabled'] = True),
        'Automatic staging must not inherit backed return variation');
      Check(not LApp.StageOpeningReturn('4', True),
        'An invalid return bar must not be staged');
      Check(Pos('Guitar exchange', LMarkup) > 0,
        'Answer inspection must preserve the precise guitar exchange evidence');
      TJSObject(LPhrase['opening'])['backed_answers'] := 3;
      LApp.ShowOpening(LPhrase);
      LMarkup := String(LHost['innerHTML']);
      Check((Pos('3 compatible measured endings', LMarkup) > 0) and
        (Pos('preserving the hook timing', LMarkup) > 0) and
        (Pos('retain the original hook', LMarkup) > 0) and
        (Pos('usual variation', LMarkup) > 0),
        'X-Ray must report compatible answer choices without making them mandatory');
      LOpening := TJSObject(LPhrase['opening']);
      JSDelete(LOpening, 'develop_answer');
      LOpening['automatic_figure'] := True;
      LOpening['figure_candidates'] := 2;
      LOpening['figure_selected'] := True;
      LOpening['automatic_answers'] := True;
      TJSArray(LPhrase['phrases']).push(TJSJSON.parse(
        '{"start_bar":6,"end_bar":7,"return_suggested":true,"plays_hook":false,' +
        '"hook_answer":{"kind":"backed","prior_weight":17,"weight":29,"motion":-7}}'));
      LApp.ShowOpening(LPhrase);
      LMarkup := String(LHost['innerHTML']);
      Check((Pos('WFC chose a repeating figure', LMarkup) > 0) and
        (Pos('WFC had measured return choices', LMarkup) > 0) and
        (Pos('available choices, not a claim that a measured ending played', LMarkup) > 0),
        'Automatic Review evidence must distinguish selected rhythm from available endings');
      Check((Pos('Bar 7 · passed over · backed ending considered', LMarkup) > 0) and
        (Pos('weight 17→29', LMarkup) > 0) and (Pos('motion -7', LMarkup) > 0),
        'An unplayed automatic answer must expose its real weights without claiming playback');
    end;

    procedure CheckThemeEvidence;
    var
      LPrevious: JSValue;
      Row: TJSObject;
      LRows: TJSArray;
      LText: String;
    begin
      LPrevious := LApp['FActiveXRay'];
      try
        Row := TJSObject(TJSJSON.parse('{"motif_slot":0,"role":"phr_learned_var","density":"cd_lyrical_hook"}'));
        Check(LApp.ThemeSummary(Row) = '', 'Invented a theme for a legacy phrase');
        Row['theme_preferences'] := TJSJSON.parse('[{"slot":0,"before":134,"weight":494,"example":0,"support_steps":11},' +
          '{"slot":1,"before":180,"weight":70,"example":0,"support_steps":0}]');
        LApp['FActiveXRay'] := TJSJSON.parse('{"learned_style":{"motif_bank":{"motifs":[{"examples":[' +
          '{"sample_rate":100,"first_frame":178,"recurrence":{"first_frame":759,"lead_matches":11}}]}]}}}');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('WFC chose idea 1', LText) > 0) and (Pos('Idea 2', LText) = 0) and
          (Pos('134 → 494', LText) > 0) and (Pos('1.78 and 7.59 s', LText) > 0),
          'Missing selected theme or source intervals');
        Check(Pos('Recording estimate', LText) = 0, 'Legacy data lacks duration support');
        Row['start_bar'] := 0;
        Row['end_bar'] := 1;
        TJSObject(LApp['FActiveXRay'])['score'] := TJSJSON.parse('{"sample_rate":100,"bar_frames":[0,200,400],' +
          '"lead_by_bar":[{"attacks":1,"join_requests":0,"entries":[[0,85]]},' +
          '{"attacks":3,"join_requests":1,"join_entries":[1],"entries":[[210,84],[250,78],[350,61]],' +
          '"held_tone_hz":{"0":[[225,190,360,510],[235,65,0,200]],"2":[[349,310,500,430]]},' +
          '"tone_hz":{"0":[200,0,600],"1":[50,600,300],"2":[200,400,600]}}]}');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('class="lead-tone" data-at="1"', LText) > 0) and
          (Pos('200 · — · 600 Hz', LText) > 0) and (Pos('M0 25L18 25L36 25M72 5', LText) > 0),
          'Missing tone evidence should leave a gap inside the second attack');
        Check((Pos('Held +150', LText) > 0) and (Pos('190 · 360 · 510 Hz', LText) > 0) and
          (Pos('Held +250', LText) = 0) and (Pos('310 · 500 · 430 Hz', LText) = 0),
          'A held tone needs valid frequencies and a frame after the attack');
        Check((Pos('class="lead-tone" data-at="0"', LText) = 0) and
          (Pos('class="lead-tone" data-at="2"', LText) = 0), 'Invented missing or invalid tone');
        Check((Pos('class="lead-tone" data-at="3"', LText) > 0) and
          (Pos('M0 25L18 25L36 20M36 20L54 15L72 10', LText) > 0),
          'Tone centers should meet halfway between adjacent thirds');
        Check((Pos('class="lead-joins" d="M202 40Q221 54 240 40"', LText) > 0) and
          (Pos('78 · Join requested', LText) > 0), 'Join must mark the correct inner attack');
        LRows := TJSArray(TJSObject(TJSObject(LApp['FActiveXRay'])['score'])['lead_by_bar']);
        TJSObject(LRows[0])['pitches'] := TJSJSON.parse('[[58]]');
        TJSObject(LRows[1])['pitches'] := TJSJSON.parse('[[53],[58],[58,65]]');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('F3 · Down 5 semitones', LText) > 0) and
          (Pos('Bb3 · Up 5 semitones', LText) > 0) and (Pos('Bb3 + F4'#10'Bar', LText) > 0),
          'Played intervals across a bar and two pitches on one attack');
        TJSObject(LRows[1])['pitches'] := TJSJSON.parse('[[53,60],[58],[180]]');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('F3 + C4', LText) > 0) and (Pos('semitones', LText) = 0) and
          (Pos('data-frame="350"', LText) > 0), 'Chord or invalid pitch must not invent an interval or hide a cue');
        TJSObject(LRows[1])['join_entries'] := TJSJSON.parse('[0.5]');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('class="lead-joins"', LText) = 0) and (Pos('Requested joins · 1', LText) > 0),
          'Invalid entry index must leave just the known total');
        LText := LApp.ThemeSummary(TJSObject(TJSJSON.parse('{"start_bar":0,"end_bar":1}')));
        Check((Pos('>Lead notes</summary>', LText) > 0) and (Pos('class="lead-cue"', LText) > 0) and
          (Pos('WFC chose', LText) = 0), 'Performed lead must be reachable without a theme choice');
        TJSObject(TJSArray(Row['theme_preferences'])[0])['sounding_steps'] := 13;
        Row['theme_line'] := TJSJSON.parse('{"step_budget":11,"selected_steps":[0,1,2,3,4,5,6,7,8,10,11],"backing_accents":[2]}');
        Row['density_preferences'] := TJSJSON.parse('[{"density":"cd_driving_peak","steps":13,"before":6,"weight":55}]');
        LApp['FActiveXRay'] := TJSJSON.parse('{"learned_style":{"motif_bank":{"motifs":[' +
          '{"actions":[1,2,1,1,1,1,1,2,1,0,1,1,0,1,1,0]}]}}}');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('Recording estimate · 13 steps', LText) > 0) and
          (Pos('Density weight 6 → 55', LText) > 0), 'Recording and density evidence');
        Check(Pos('Bass link', LText) = 0, 'Inferred a bass link from a backing accent');
        TJSObject(Row['theme_line'])['backing_accents'] := TJSJSON.parse('[2,5,9]');
        TJSObject(Row['theme_line'])['bass_anchors'] := TJSJSON.parse('[2,5,9]');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('Bass link · steps 3, 6<', LText) > 0) and (Pos('theme-bass', LText) > 0),
          'Show only retained bass links with one-based steps');
        TJSObject(Row['theme_line'])['turn'] := TJSJSON.parse(
          '{"steps":[7,8,9,10],"octave_choices":[8,10],"returns":[8]}');
        LText := LApp.ThemeSummary(Row);
        Check((Pos('On step 9, WFC chose a return', LText) > 0) and
          (Pos('On step 11, WFC chose', LText) = 0), 'Show the octave choice only after a retained attack');
        TJSObject(TJSObject(Row['theme_line'])['turn'])['returns'] := TJSJSON.parse('[]');
        Check(Pos('On step 9, WFC chose the estimated octave leap', LApp.ThemeSummary(Row)) > 0,
          'Distinguish the estimated leap from the closer alternative');
        TJSObject(TJSObject(Row['theme_line'])['turn'])['returns'] := Null;
        Check(Pos('octave uncertain', LApp.ThemeSummary(Row)) = 0, 'Guessed an incomplete octave decision');
        TJSObject(TJSArray(Row['theme_preferences'])[0])['sounding_steps'] := 12;
        Check(Pos('Recording estimate', LApp.ThemeSummary(Row)) = 0, 'Hide a mismatched source strip');
        Row['role'] := 'phr_breath';
        Check(Pos('Theme considered', LApp.ThemeSummary(Row)) > 0, 'Breath claimed a learned theme');
        Row['role'] := 'phr_learned_motif';
        Row['motif_slot'] := 1;
        Check(Pos('Theme considered', LApp.ThemeSummary(Row)) > 0, 'Unchosen theme shown as selected');
        LApp['FActiveXRay'] := nil;
        Check(Pos('Source estimates', LApp.ThemeSummary(Row)) = 0, 'Invented missing source times');
      finally
        LApp['FActiveXRay'] := LPrevious;
      end;
    end;
    procedure CheckMotifCues;
    var
      LRows, LCues: TJSArray;
      LClock: TJSObject;
    begin
      LRows := TJSArray(TJSJSON.parse('[' +
        '{"role":"phr_learned_motif","start_bar":0,"end_bar":1,"motif_slot":0},' +
        '{"role":"phr_breath","start_bar":2,"end_bar":3,"motif_slot":0},' +
        '{"role":"phr_learned_var","start_bar":4,"end_bar":5,"motif_slot":0},' +
        '{"role":"phr_learned_motif","start_bar":6,"end_bar":7,"motif_slot":0},' +
        '{"role":"phr_learned_motif","start_bar":8,"end_bar":9,"motif_slot":0},' +
        '{"role":"phr_learned_motif","start_bar":10,"end_bar":11,"motif_slot":0}]'));
      LClock := TJSObject(TJSJSON.parse('{"sample_rate":10,"bar_frames":[0,20,41,63,86,110,135,161,188,216,245,275,306],' +
        '"performed":[{"start_frame":0,"notes":[{"role":2,"attack":true}]},' +
        '{"start_frame":41,"notes":[{"role":2,"attack":true}]},' +
        '{"start_frame":111,"notes":[{"role":2,"attack":true}]},' +
        '{"start_frame":135,"notes":[{"role":0,"attack":true},{"role":2,"attack":false}]},' +
        '{"start_frame":188,"notes":[{"role":2,"attack":true}]}]}'));
      LCues := LRoll.JobMotifCues(LClock, LRows);
      Check(LCues.join(',') = '4,-1,8,-1,0,-1', 'Cue only played lead motifs and cycle to first use');
      TJSObject(LRows[2])['plays_hook'] := True;
      TJSObject(LRows[4])['motif_slot'] := 1;
      Check(LRoll.JobMotifCues(LClock, LRows).join(',') = '-1,-1,-1,-1,-1,-1',
        'Hook override or other slot acquired a motif cue');
      LClock['cells'] := LClock['performed'];
      LClock['performed'] := nil;
      TJSObject(LRows[4])['motif_slot'] := 0;
      Check(Integer(LRoll.JobMotifCues(LClock, LRows)[0]) = -1, 'Guessed motif playback from plan');
    end;
    procedure CheckReplies(const APrefix, AMode: String);
    begin
      Element(APrefix + '-hook')['checked'] := False;
      LSwitch := Element(APrefix + '-replies');
      LSwitch['value'] := 'auto';
      LMg := nil;
      Check(LApp.ReadOpening(APrefix, LMg) and (LMg = nil), 'Default replies should not request a hook');
      LSwitch['value'] := AMode;
      Check(LApp.ReadOpening(APrefix, LMg) and (LMg <> nil), 'Missing reply override');
      LD := TJSObject(LMg['directions']);
      Check((LD['opening'] = False) and (LD['replies'] = AMode), 'Reply mode enabled an opening');
    end;
  begin
    CheckReplies('style-gen', 'through');
    CheckReplies('learn-pop', 'single');
    Check(Pos('Mix kick', TProgressText(LUnits['pythian.studio.progress']).StudioStageText(
      'physical_drums_mix')) > 0, 'Unlabeled drum channel stage');
    LRoll := TRoll(LUnits['pythian.studio.canvas']);
    CheckMotifCues;
    CheckRollAttacks;
    CheckBackingReadout;
    CheckOpeningFigure;
    CheckThemeEvidence;
    LScore := TJSObject(TJSJSON.parse('{"sample_rate":48000,"performed":[' +
      '{"start_frame":400,"drums":[{"drum":2,"midi":46}]},' +
      '{"start_frame":48000,"drums":[{"drum":1,"midi":46},{"drum":2,"midi":42}]},' +
      '{"drums":[{"drum":2,"midi":46}]},' +
      '{"start_frame":62400,"drums":[{"drum":2,"midi":46,"attack_offset_frames":1200}]}]}'));
    Check((LRoll.JobCymbalCues(LScore, 46).join(',') = '0,1.175') and
      (LRoll.JobCymbalCues(LScore, 42).join(',') = '0.85') and
      (LRoll.JobCymbalCues(LScore, 49).length = 0), 'Cymbal cue lost performed time, lane or key');
    LScore['sample_rate'] := 0;
    Check((LRoll.JobCymbalCues(LScore, 46).length = 0) and
      (LRoll.JobCymbalCues(nil, 46).length = 0), 'Cymbal cue without a clock');
    LScore := TJSObject(TJSJSON.parse('{"sample_rate":48000,"bar_frames":[0,100800,182400],' +
      '"cells":[{"start_frame":0,"frame_count":100800}],' +
      '"performed":[{"start_frame":0,"frame_count":48000},{"start_frame":48000,"frame_count":52800}]}'));
    Check(LRoll.JobRollCells(LScore).length = 2, 'Preview lost subdivisions');
    Check(LRoll.JobRollSeconds(LScore) = 2.1, 'Preview stretched to full duration');
    Check((LRoll.JobBarSeconds(LScore, 1) = 2.1) and (LRoll.JobBarSeconds(LScore, 2) < 0),
      'Bar lookup ignored a tempo change or included the tail');
    Check((LRoll.JobReplySeconds(LScore, 0, 1, 0) = 0) and
      (Abs(LRoll.JobReplySeconds(LScore, 0, 1, 8) - 1.8375) < 0.0001) and
      (Abs(LRoll.JobReplySeconds(LScore, 0, 1, 12) - 2.7375) < 0.0001),
      'Reply lead-in must use the local bar clock');
    LScore['total_cells'] := 12;
    Check((Abs(LRoll.JobReplySeconds(LScore, 0, 1, 11) - 2.95) < 0.0001) and
      (LRoll.JobReplySeconds(LScore, 0, 1, 12) < 0) and
      (LRoll.JobReplySeconds(LScore, 0, 0, 8) < 0) and
      (LRoll.JobReplySeconds(nil, 0, 1, 0) < 0),
      'Reply cue outside a short final bar');
    LScore['total_cells'] := 16;
    LApp.SetPlaybackJob('phrase-take');
    LApp['FResultAudioSlot'] := 'after';
    LAudio['paused'] := True;
    LApp['FLoopStart'] := 8;
    LApp['FLoopEnd'] := 9;
    LApp.HandleVoxelSeek(LRoll.JobBarSeconds(LScore, 1));
    Check((LAudio['currentTime'] = 2.1) and Boolean(LAudio['paused']) and
      (Double(LApp['FLoopEnd']) < 0), 'Cue fought a loop or started a paused take');
    LApp['FActiveScore'] := LScore;
    LApp['FActiveXRayJobId'] := 'phrase-take';
    LApp['FResultPart'] := 2;
    LApp.ToggleScoreLoop('phrase-take', 1, 1);
    Check((LApp['FLoopStart'] = 2.1) and (LApp['FLoopEnd'] = 3.8) and
      Boolean(LAudio['paused']) and (LApp['FResultPart'] = 2),
      'Loop must preserve the paused stem and end on the actual last bar');
    LApp.ToggleScoreLoop('old-take', 0, 1);
    LApp.ToggleScoreLoop('phrase-take', 0, 2);
    Check((LApp['FLoopStart'] = 2.1) and (LApp['FLoopEnd'] = 3.8),
      'Stale or incomplete phrase replaced the selected loop');
    LAudio['paused'] := False;
    LAudio['currentTime'] := 3.8;
    Check(LApp.RepeatPhrase(False) and (LAudio['currentTime'] = 2.1),
      'The terminal phrase included the release tail');
    LApp.ToggleScoreLoop('phrase-take', 0, 1);
    Check((LAudio['currentTime'] = 0) and (LApp['FLoopEnd'] = 3.8) and not Boolean(LAudio['paused']),
      'Switching to a longer phrase must cue the first bar without stopping');
    LAudio['currentTime'] := 1.3;
    LApp.ToggleScoreLoop('phrase-take', 0, 1);
    Check((LAudio['currentTime'] = 1.3) and (Double(LApp['FLoopEnd']) < 0),
      'Toggling off the phrase should not move the playhead');
    LScore['bar_frames'] := TJSJSON.parse('[0,100800,92000,182400]');
    Check(LRoll.JobPhraseEndSeconds(LScore, 0, 2) < 0, 'Skipped a backwards internal boundary');
    LScore['performed'] := nil;
    LScore['bar_frames'] := TJSArray.new;
    Check((LRoll.JobRollCells(LScore).length = 1) and (LRoll.JobRollSeconds(LScore) = 0) and
      (LRoll.JobBarSeconds(LScore, 0) < 0), 'Missing clock should keep the plan without guessed seeks');
  end;

  procedure CheckPlayerReceipt;
  var
    Card, Rows, XRay: TJSObject;
    Lines: String;
    Saved: JSValue;
    function Capture: TJSObject;
    begin
      Result := Element('');
      Result['appendChild'] := procedure(Item: TJSObject)
        begin
          if isString(Item['textContent']) then Lines := Lines + '|' + String(Item['textContent']);
        end;
    end;
  begin
    Card := Element('xray-phys-card');
    Rows := Element('xray-phys-rows');
    Saved := LDocument['createElement'];
    try
      LDocument['createElement'] := @Capture;
      XRay := TJSObject(TJSJSON.parse('{"instruments":["default","pad","lead"],' +
        '"recipe_instruments":["bass","fuzz-guitar","lead"],"physical_modeling":{"active":true,' +
        '"roles":[{"role":"harmony-voice","notes":105,"rigs":1,"players":[' +
        '{"instrument":"crunch-guitar","notes":105,"amp_gain_db":6.7}]}]}}'));
      Lines := '';
      LApp.RenderPhysicalModelingXRayCard(XRay);
      Check((Pos('Played · Crunch guitar', Lines) > 0) and (Pos('Recipe · Fuzz guitar', Lines) > 0),
        'Saved recipe differs from the actual harmony player');
      XRay['recipe_instruments'] := undefined;
      Lines := '';
      LApp.RenderPhysicalModelingXRayCard(XRay);
      Check((Pos('Recipe', Lines) = 0) and (Pos('Crunch guitar', Lines) > 0),
        'Editor defaults never become saved recipe evidence');
      XRay := TJSObject(TJSJSON.parse('{"physical_modeling":{"active":false,' +
        '"drums":{"active":true,"kit":"rich_studio"}}}'));
      Lines := '';
      LApp.RenderPhysicalModelingXRayCard(XRay);
      Check(isUndefined(Card['hidden']) and (Pos('Rich studio', Lines) > 0) and
        (Pos('hits unknown', Lines) > 0), 'Drums alone remain visible with unknown hit count');
      LApp.RenderPhysicalModelingXRayCard(TJSObject.new);
      Check(not isUndefined(Card['hidden']), 'No stale players when a receipt is missing');
    finally
      LDocument['createElement'] := Saved;
    end;
  end;

  procedure CheckFilters;
  var
    LOptions, LToggle, LCount, LClear, LTab: TJSObject;
    LShelves, LSelected: TJSRegExp;
    LActive: Integer;
  begin
    Check(LApp['FPlayerShelf'] = 'tracks', 'Studio starts on All Tracks');
    LShelves := TJSRegExp.new('<button\b[^>]*\sdata-shelf\s*=\s*["'']([^"'']+)["''][^>]*>', 'g');
    LSelected := TJSRegExp.new('\saria-selected\s*=\s*["'']true["'']');
    LActive := 0;
    repeat
      LTab := LShelves.execFull(LHtml);
      if LTab = nil then Break;
      if LSelected.test(String(LTab['0'])) then
      begin
        Inc(LActive);
        Check(LTab['1'] = LApp['FPlayerShelf'], 'Selected tab matches initial Stage view');
      end;
    until False;
    Check(LActive = 1, 'Exactly one Stage shelf is selected');
    LOptions := Element('player-filter-options');
    LToggle := Element('btn-player-filters-toggle');
    LCount := Element('player-filter-count');
    LClear := Element('btn-player-filters-clear');
    LApp.SetPlayerFiltersOpen(True);
    Check(isUndefined(LOptions['hidden']) and (LToggle['aria-expanded'] = 'true'), 'Filter disclosure opens');
    LApp['FPlayerSearch'] := 'take';
    LApp.SetPlayerFilters('fits', 'today');
    Check((LCount['textContent'] = '2') and isUndefined(LClear['hidden']), 'Count both active filters');
    LApp.SetPlayerFilters('', '');
    Check((LCount['textContent'] = '0') and not isUndefined(LClear['hidden']) and
      (LApp['FPlayerSearch'] = 'take'), 'Clear date and fit without losing search');
    LApp.SetPlayerFiltersOpen(False);
    Check(not isUndefined(LOptions['hidden']) and (LToggle['aria-expanded'] = 'false'), 'Filter disclosure closes');
  end;
  function CheckInpaintAsyncAndDraftRecovery: TJSPromise; async;
  var
    LInp: TWorkbench;
    LWorkspace: TWorkspace;
    LTa, LStat, LBadge, LConflictBox, LDataA, LDataB, LGraphObj, LTombObj: TJSObject;
    LPlanA, LPlanB, LStored: String;
    LResolveA, LResolveB, LRejectA: JSValue;
    LP1, LP2: TJSPromise;
    LFetchMode: Integer;
    LRespStatus: Integer;
    LRespBody: String;
    function FakeFetch(const AUrl, AMethod, ABody: String): TJSPromise;
    var
      LUrlCopy, LBodyCopy: String;
      LStatusCopy: Integer;
    begin
      LUrlCopy := AUrl;
      LBodyCopy := LRespBody;
      LStatusCopy := LRespStatus;
      if LFetchMode = 1 then
      begin
        { Deferred promise pair for W1 stale async response ordering tests }
        asm
          return new Promise(function(resolve, reject) {
            if (LUrlCopy.indexOf('job=job-a') >= 0 || LResolveA === null) {
              LResolveA = resolve;
              LRejectA = reject;
            } else {
              LResolveB = resolve;
            }
          });
        end;
      end
      else
      begin
        { Resolving mock response for W3 ApplyWfcDirections tests }
        asm
          return Promise.resolve({
            ok: (LStatusCopy >= 200 && LStatusCopy < 300),
            status: LStatusCopy,
            text: function() { return Promise.resolve(LBodyCopy); },
            json: function() { return Promise.resolve(JSON.parse(LBodyCopy)); }
          });
        end;
      end;
    end;
  begin
    { W4 HTML label & touch control audit }
    Check((Pos('>Blame<', LHtml) = 0) and (Pos('>Blame 3D<', LHtml) = 0) and
          (Pos('Git Blame', LHtml) = 0),
      'W4 studio.html replaces visible Git Blame / Blame labels with Edit History');
    Check((Pos('id="btn-inp-pan-left"', LHtml) > 0) and (Pos('id="btn-inp-pan-right"', LHtml) > 0) and
          (Pos('History 3D', LHtml) > 0) and (Pos('Edit History', LHtml) > 0),
      'W4 studio.html exposes touch pan buttons and Edit History / History 3D labels');
    Check((Pos('studio.css?v=122', LHtml) > 0) and (Pos('studio.js?v=150', LHtml) > 0),
      'W4 studio.html bumps cachebuster versions to css?v=122 and js?v=150');

    { W1 & W3 behavioral tests on compiled TStudioInpaintWorkbench (all Promises awaited to full settlement) }
    LContext['addEventListener'] := @Ignore;
    asm
      if (!LContext.sessionStorage) {
        var _store = Object.create(null);
        LContext.sessionStorage = {
          getItem: function(k) { return Object.prototype.hasOwnProperty.call(_store, k) ? _store[k] : null; },
          setItem: function(k, v) { _store[k] = String(v); },
          removeItem: function(k) { delete _store[k]; }
        };
      }
    end;
    LTa := Element('wfc-script-input');
    LStat := Element('wfc-edit-status');
    LBadge := Element('wfc-insp-badge');
    Element('wfc-insp-origin');
    Element('wfc-passes-strip');
    Element('wfc-cell-title');
    Element('wfc-cell-counts');
    Element('wfc-cell-meta');
    Element('wfc-alternatives-list');
    Element('wfc-performed-notes');
    Element('wfc-soft-banner');
    LConflictBox := Element('wfc-conflict-box');
    LPlanA := StringOfChar('a', 64);
    LPlanB := StringOfChar('b', 64);
    LDataA := TJSObject.new; LDataA['job_id'] := 'job-a'; LDataA['plan_sha256'] := LPlanA;
    LDataB := TJSObject.new; LDataB['job_id'] := 'job-b'; LDataB['plan_sha256'] := LPlanB;

    LWorkspace := TWorkspace(LUnits['pythian.studio.workspace']);
    LTombObj := TJSObject.new;
    LTombObj['job_id'] := 'job-a';
    LTombObj['plan_sha256'] := LPlanA;
    LTombObj['script'] := '';
    LTombObj['rev'] := 7;
    LTombObj['cleared'] := True;
    Check(LWorkspace.ValidWfcDraftTombstone('job-a', LPlanA, LTombObj) and
          (not LWorkspace.ValidWfcDraft('job-a', LPlanA, LTombObj)) and
          (not LWorkspace.ValidWfcDraftTombstone('job-b', LPlanA, LTombObj)) and
          (not LWorkspace.ValidWfcDraftTombstone('job-a', LPlanB, LTombObj)),
      'W3 ValidWfcDraftTombstone validates cleared tombstone bound to job_id + plan_sha256 + numeric rev');

    LInp := TWorkbench(TJSObject(LUnits['pythian.studio.inpaint'])['TStudioInpaintWorkbench']).CreateInstance(
      'Create$1', TJSArray.new(@FakeFetch, nil, nil, nil));

    { W1 settled test: Job A graph fetch resolves AFTER Job B graph fetch -> final FWfcGraph & DOM MUST keep Job B! }
    LFetchMode := 1;
    LResolveA := nil; LResolveB := nil;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LP1 := LInp.LoadWfcGraphSnapshot(1, 0, 'lead', 'graph1.voice.lead');
    LInp['FJobId'] := 'job-b';
    LInp['FData'] := LDataB;
    LP2 := LInp.LoadWfcGraphSnapshot(2, 0, 'bass', 'graph1.voice.bass');
    Check((LResolveA <> nil) and (LResolveB <> nil), 'W1 captured both deferred WFC graph fetches');
    asm
      LResolveB({ ok: true, status: 200, json: function() { return Promise.resolve({ job_id: 'job-b', selected_pass_id: 'graph1.voice.bass', total_bars: 12, total_cells: 96, tempo_bpm: 118, passes: [] }); } });
    end;
    await(JSValue, LP2);
    LGraphObj := TJSObject(LInp['FWfcGraph']);
    Check((LGraphObj <> nil) and (String(LGraphObj['job_id']) = 'job-b') and
          (Pos('12 bars', String(LBadge['textContent'])) > 0) and
          (Pos('118 BPM', String(LBadge['textContent'])) > 0),
      'W1 settled Job B graph response populates FWfcGraph and badge DOM');
    { Now settle the stale Job A graph fetch and verify it NEVER overwrites Job B state or badge DOM! }
    asm
      LResolveA({ ok: true, status: 200, json: function() { return Promise.resolve({ job_id: 'job-a', selected_pass_id: 'graph1.voice.lead', total_bars: 4, total_cells: 32, tempo_bpm: 80, passes: [] }); } });
    end;
    await(JSValue, LP1);
    LGraphObj := TJSObject(LInp['FWfcGraph']);
    Check((LGraphObj <> nil) and (String(LGraphObj['job_id']) = 'job-b') and
          (String(LGraphObj['selected_pass_id']) = 'graph1.voice.bass') and
          (Pos('12 bars', String(LBadge['textContent'])) > 0) and
          (Pos('80 BPM', String(LBadge['textContent'])) = 0),
      'W1 stale settled Job A graph response does NOT overwrite Job B FWfcGraph or badge DOM');

    { W3 settled HTTP 500 failure preserves unsent draft in sessionStorage & renders error status }
    LFetchMode := 2;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LTa['value'] := 'lock lead bars 1..2 active label "w3_keep";';
    LInp.SaveWfcDraft;
    LRespStatus := 500;
    LRespBody := 'server unavailable';
    await(JSValue, LInp.ApplyWfcDirections);
    LStored := '';
    asm
      var s1 = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = s1 ? String(s1) : '';
    end;
    Check((Pos('w3_keep', LStored) > 0) and (Pos('HTTP 500', String(LStat['textContent'])) > 0),
      'W3 settled HTTP 500 failure preserves unsent WFC draft in sessionStorage and reports status');

    { Simulate queued HTTP 200 followed by worker failure notification -> draft MUST restore when no newer edit exists! }
    LInp.RecordWfcSubmission('child-fail-1', 'job-a', LPlanA, 'lock lead bars 1..2 active label "w3_restore";', 5);
    asm
      LContext.sessionStorage.removeItem('pythian.studio.wfcdraft.v1.job-a');
    end;
    LTa['value'] := '';
    LInp.NotifyRevisionFinished('child-fail-1', False);
    LStored := '';
    asm
      var s2 = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = s2 ? String(s2) : '';
    end;
    Check((Pos('w3_restore', LStored) > 0) and (Pos('w3_restore', String(LTa['value'])) > 0),
      'W3 later worker failure restores failed WFC script draft to sessionStorage and editor');

    { W3 newer-draft protection: if operator edited & saved a newer draft while child-fail-2 was running,
      failure of child-fail-2 MUST NOT overwrite sessionStorage or textarea! }
    LInp.RecordWfcSubmission('child-fail-2', 'job-a', LPlanA, 'lock lead bars 1..2 active label "old_failed";', 5);
    LTa['value'] := 'prefer bass bars 3..4 active label "newer_unsent_edit";';
    LInp.SaveWfcDraft;
    LInp.NotifyRevisionFinished('child-fail-2', False);
    LStored := '';
    asm
      var s3 = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = s3 ? String(s3) : '';
    end;
    Check((Pos('newer_unsent_edit', LStored) > 0) and (Pos('old_failed', LStored) = 0) and
          (Pos('newer_unsent_edit', String(LTa['value'])) > 0) and
          (Pos('kept your newer', String(LStat['textContent'])) > 0),
      'W3 worker failure NEVER overwrites a newer draft edited after submission');

    { W3 deliberate-clear tombstone: Submit A -> HTTP 200 queued -> Save B -> Clear B -> Fail A -> Reload! }
    LFetchMode := 2;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LTa['value'] := 'lock lead bars 1..2 active label "submitted_a";';
    LInp.SaveWfcDraft;
    LRespStatus := 200;
    LRespBody := '{"job_id":"child-clear-1","request_sha256":"' + LPlanA + '"}';
    await(JSValue, LInp.ApplyWfcDirections);
    { Operator writes B, saves B, then deliberately clears textarea to empty }
    LTa['value'] := 'prefer bass bars 2..3 active label "draft_b";';
    LInp.SaveWfcDraft;
    LTa['value'] := '';
    LInp.SaveWfcDraft;
    LStored := '';
    asm
      var sTomb = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = sTomb ? String(sTomb) : '';
    end;
    Check((Pos('"cleared":true', LStored) > 0) and (Pos('draft_b', LStored) = 0) and (Pos('submitted_a', LStored) = 0),
      'W3 deliberate clear after Save B stores a cleared tombstone with monotonic revision');
    { Late failure of child-clear-1 MUST respect the deliberate clear and NOT repopulate submitted_a! }
    LInp.NotifyRevisionFinished('child-clear-1', False);
    LStored := '';
    asm
      var sAfterFail = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = sAfterFail ? String(sAfterFail) : '';
    end;
    Check((String(LTa['value']) = '') and (Pos('"cleared":true', LStored) > 0) and
          (Pos('submitted_a', LStored) = 0) and (Pos('kept your cleared draft', String(LStat['textContent'])) > 0),
      'W3 late failure after Submit A -> Save B -> Clear B keeps editor clear and does not repopulate A');
    { Simulated reload via RestoreWfcDraft keeps textarea empty and preserves tombstone }
    LTa['value'] := 'stale_before_reload';
    LStat['textContent'] := 'reload-clean';
    LInp.RestoreWfcDraft;
    LStored := '';
    asm
      var sReload = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = sReload ? String(sReload) : '';
    end;
    Check((String(LTa['value']) = '') and (Pos('"cleared":true', LStored) > 0) and
          (String(LStat['textContent']) = 'reload-clean'),
      'W3 reload after deliberate clear leaves editor empty without restoring A or deleting tombstone');

    { W1 settled stale EvaluateWfcDirections across take switch }
    LFetchMode := 1;
    LResolveA := nil; LResolveB := nil;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LTa['value'] := 'prefer lead bars 1..1 active;';
    LInp['FWfcLastEval'] := nil;
    LStat['textContent'] := 'clean-status';
    LP1 := LInp.EvaluateWfcDirections;
    Check(LResolveA <> nil, 'W1 captured deferred EvaluateWfcDirections fetch for job-a');
    { Switch take to job-b before job-a evaluate resolves }
    LInp['FJobId'] := 'job-b';
    LInp['FData'] := LDataB;
    LInp['FWfcEvalReqSeq'] := Integer(LInp['FWfcEvalReqSeq']) + 1;
    LInp['FWfcLastEval'] := nil;
    LStat['textContent'] := 'job-b-status';
    asm
      LResolveA({ ok: true, status: 200, json: function() { return Promise.resolve({ ok: true, directives: 1, soft_count: 1, hard_count: 0, conflicts: [] }); } });
    end;
    await(JSValue, LP1);
    Check((String(LStat['textContent']) = 'job-b-status') and (LInp['FWfcLastEval'] = nil),
      'W1 settled stale EvaluateWfcDirections after take switch does NOT overwrite job-b status or FWfcLastEval');

    { W1 settled stale EvaluateWfcDirections on SAME take after operator edits/clears draft }
    LFetchMode := 1;
    LResolveA := nil; LResolveB := nil;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LTa['value'] := 'prefer lead bars 1..1 active;';
    LInp['FWfcLastEval'] := nil;
    LStat['textContent'] := 'same-take-before-edit';
    LP1 := LInp.EvaluateWfcDirections;
    Check(LResolveA <> nil, 'W1 captured deferred same-take EvaluateWfcDirections fetch');
    { Operator changes draft on the SAME take while dry-run is in flight }
    LTa['value'] := 'lock bass bars 2..2 rest;';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'same-take-edited';
    asm
      LResolveA({ ok: true, status: 200, json: function() { return Promise.resolve({ ok: true, directives: 1, soft_count: 1, hard_count: 0, conflicts: [] }); } });
    end;
    await(JSValue, LP1);
    Check((String(LStat['textContent']) = 'same-take-edited') and (LInp['FWfcLastEval'] = nil),
      'W1 settled stale EvaluateWfcDirections after same-take draft change does NOT paint stale dry-run status');

    { Fourth-review W1/W3: Late Apply 422 with real hard_contradictions MUST NOT overwrite newer same-take Bass lock,
      status, or conflict box, and RelaxLastHardLockAndRecheck must NOT touch the newer Bass lock! }
    LFetchMode := 1;
    LResolveA := nil; LRejectA := nil;
    LInp['FJobId'] := 'job-a';
    LInp['FData'] := LDataA;
    LTa['value'] := 'lock lead bars 1..2 active label "old_lead_lock";';
    LInp.SaveWfcDraft;
    LP1 := LInp.ApplyWfcDirections;
    Check(LResolveA <> nil, 'W1/W3 captured deferred ApplyWfcDirections for Lead lock');
    LTa['value'] := 'lock bass bars 3..4 rest label "newer_bass_lock";';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'bass-lock-draft-clean';
    asm
      LResolveA({
        ok: false,
        status: 422,
        text: function() {
          return Promise.resolve(JSON.stringify({
            valid: false,
            hard_contradictions: [{
              pass_name: 'graph1.voice.lead',
              reason: 'Lead range empty',
              conflicting_rules: ['old_lead_lock'],
              suggested_relaxation: 'Relax lead lock'
            }]
          }));
        }
      });
    end;
    await(JSValue, LP1);
    Check((String(LTa['value']) = 'lock bass bars 3..4 rest label "newer_bass_lock";') and
          (String(LStat['textContent']) = 'bass-lock-draft-clean') and
          (String(LConflictBox['innerHTML']) = '') and
          (LInp['FWfcLastEval'] = nil),
      'W1/W3 late Apply 422 hard_contradictions does NOT annotate newer same-take Bass lock or conflict UI');
    LInp.RelaxLastHardLockAndRecheck;
    Check(Pos('lock bass bars 3..4 rest', String(LTa['value'])) = 1,
      'W1/W3 RelaxLastHardLockAndRecheck does NOT mutate newer Bass lock after stale 422');

    { Fourth-review W1/W3: Late Apply 422 after intervening deliberate clear keeps editor clear & conflict box empty }
    LFetchMode := 1;
    LResolveA := nil; LRejectA := nil;
    LTa['value'] := 'lock lead bars 1..2 active label "cleared_lead_lock";';
    LInp.SaveWfcDraft;
    LP1 := LInp.ApplyWfcDirections;
    LTa['value'] := '';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'cleared-draft-status';
    asm
      LResolveA({
        ok: false,
        status: 422,
        text: function() {
          return Promise.resolve('{"valid":false,"hard_contradictions":[{"pass_name":"lead","reason":"conflict"}]}');
        }
      });
    end;
    await(JSValue, LP1);
    Check((String(LTa['value']) = '') and (String(LStat['textContent']) = 'cleared-draft-status') and
          (String(LConflictBox['innerHTML']) = '') and (LInp['FWfcLastEval'] = nil),
      'W1/W3 late Apply 422 after intervening clear leaves editor clear and conflict UI empty');

    { Fourth-review W1/W3: Late Apply HTTP 200 tracks queued child independently while preserving newer draft & status }
    LFetchMode := 1;
    LResolveA := nil; LRejectA := nil;
    LTa['value'] := 'prefer lead bars 1..2 active label "queued_lead";';
    LInp.SaveWfcDraft;
    LP1 := LInp.ApplyWfcDirections;
    LTa['value'] := 'prefer bass bars 3..4 rest label "newer_bass_after_queue";';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'newer-bass-before-200';
    asm
      LResolveA({
        ok: true,
        status: 200,
        text: function() {
          return Promise.resolve(JSON.stringify({
            job_id: 'child-late-200',
            request_sha256: LPlanA,
            evaluation: { start_cell: 8, end_cell: 23, soft_exceptions: [{ reason: 'old lead soft' }] }
          }));
        }
      });
    end;
    await(JSValue, LP1);
    LStored := '';
    asm
      var sKeep = LContext.sessionStorage.getItem('pythian.studio.wfcdraft.v1.job-a');
      LStored = sKeep ? String(sKeep) : '';
    end;
    Check((String(LInp['FPendingJobId']) = 'child-late-200') and
          (Pos('newer_bass_after_queue', LStored) > 0) and
          (String(LStat['textContent']) = 'newer-bass-before-200') and
          (LInp['FWfcLastEval'] = nil),
      'W1/W3 late Apply 200 tracks queued child independently without clearing newer draft or overwriting status');

    { Fourth-review W1/W3: Late Apply HTTP 500 and network exception both respect newer same-take draft }
    LFetchMode := 1;
    LResolveA := nil; LRejectA := nil;
    LTa['value'] := 'prefer lead bars 1..1 active label "late_500";';
    LInp.SaveWfcDraft;
    LP1 := LInp.ApplyWfcDirections;
    LTa['value'] := 'prefer bass bars 2..2 rest label "keep_over_500";';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'keep-status-500';
    asm
      LResolveA({ ok: false, status: 500, text: function() { return Promise.resolve('internal failure'); } });
    end;
    await(JSValue, LP1);
    Check((String(LStat['textContent']) = 'keep-status-500') and (Pos('keep_over_500', String(LTa['value'])) > 0),
      'W1/W3 late Apply 500 does NOT overwrite newer same-take draft status');

    LFetchMode := 1;
    LResolveA := nil; LRejectA := nil;
    LTa['value'] := 'prefer lead bars 1..1 active label "late_exc";';
    LInp.SaveWfcDraft;
    LP1 := LInp.ApplyWfcDirections;
    LTa['value'] := 'prefer bass bars 2..2 rest label "keep_over_exc";';
    LInp.SaveWfcDraft;
    LStat['textContent'] := 'keep-status-exc';
    asm
      LRejectA(new Error('network reset'));
    end;
    await(JSValue, LP1);
    Check((String(LStat['textContent']) = 'keep-status-exc') and (Pos('keep_over_exc', String(LTa['value'])) > 0),
      'W1/W3 late Apply exception does NOT overwrite newer same-take draft status');

    { G1 Layer 2 unrecorded-domain rendering honesty }
    asm
      LInp.FWfcGraph = {
        total_bars: 12,
        total_cells: 96,
        tempo_bpm: 118,
        material_origin: 'measured',
        selected_pass_id: 'layer2.production_graph',
        passes: [{
          pass_id: 'layer2.production_graph',
          name: 'Production Macro Arcs & Density',
          role: 'form',
          dimension: 'form',
          origin: 'measured',
          vocabulary_size: 2,
          bar_count: 12,
          state_count: 0,
          state_count_recorded: false,
          dependencies: []
        }],
        selected_cell: {
          pass_name: 'Production Macro Arcs & Density',
          cell_index: 8,
          bar_index: 1,
          step_in_bar: 0,
          chosen_token: 'groove_0',
          chosen_human: 'Theme A · groove_0',
          choice_source: 'recorded_collapse',
          domain_source: 'unrecorded',
          domain_before_count: 0,
          domain_after_count: 0,
          valid_alternatives: [],
          catalog_size: 2,
          catalog_preview: [
            { token: 'groove_0', human: 'groove_0', is_chosen: true, origin: 'style_catalog_preview' },
            { token: 'groove_1', human: 'groove_1', is_chosen: false, origin: 'style_catalog_preview' }
          ],
          origin: 'measured',
          cell_start_sec: 2.0,
          performed_notes: []
        }
      };
    end;
    LInp.RenderWfcGraphInspector;
    LDataA := TJSObject(LElements['wfc-passes-strip']);
    LDataB := TJSObject(LElements['wfc-alternatives-list']);
    LStored := '';
    asm
      var strip = LDataA;
      var alts = LDataB;
      var childHtml = (strip && strip.children && strip.children.length > 0) ? String(strip.children[0].innerHTML || '') : '';
      var altCount = (alts && alts.children) ? alts.children.length : 0;
      LStored = childHtml + '|altCount=' + String(altCount);
    end;
    Check((Pos('Domain Unrecorded', String(TJSObject(LElements['wfc-cell-counts'])['textContent'])) > 0) and
          (Pos('catalog preview', String(LDataB['innerHTML'])) > 0) and
          (Pos('Bars=12', LStored) > 0) and (Pos('altCount=2', LStored) > 0),
      'G1 Layer 2 UI separates recorded collapse winner from unrecorded solver domain and shows Bars=12');
  end;
  procedure RunAsyncChecks; async;
  begin
    try
      await(JSValue, CheckInpaintAsyncAndDraftRecovery);
      await(JSValue, CheckLearnSnapshot);
    except
      on E: Exception do
      begin
        WriteLn('Async Studio UI check failed: ', E.Message);
        raise;
      end;
    end;
  end;
begin
  Setup;
  CheckLeadAttackDynamics;
  CheckMonitor;
  CheckWholeRecording;
  CheckPlayerReceipt;
  CheckPlayback;
  CheckPendingSubmissions;
  CheckWorkspace;
  CheckWorkspaceTransitions;
  CheckSharedAudition;
  CheckReviewDrafts;
  CheckPhraseControls;
  CheckGrooveRows;
  CheckFilters;
  CheckMixerLoop;
  CheckGenerationReturn;
  CheckBackingLayers('learn');
  CheckBackingLayers('style');
  CheckRequiredOpening('learn-pop', 'learn-layer-');
  CheckRequiredOpening('style-gen', 'style-layer-');
  RunAsyncChecks;
end;

begin
  Run;
  GChecks := 0;
  CheckStudio;
end.
