(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.source.activity;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.audio,
  pythian.chord,
  pythian.music.proposal,
  pythian.music.decisions,
  pythian.wfc.style.learner;

const
  SourceActivityDiagnosticFormat = 'pythian.wfc.source-activity.v1';
  SourceActivityDiagnosticVersion = 1;
  SourceActivityRoleCount = 6;

type
  TSourceActivityRole = (
    sarBass,
    sarHarmony,
    sarLead,
    sarKick,
    sarSnare,
    sarHat
  );

  TRoleEvidenceState = (
    resMeasuredAttack,
    resMeasuredHold,
    resMeasuredRest,
    resWeakUncertain,
    resUnknownMissing,
    resUnrecorded
  );

  TSourceActivityStageKind = (
    saskProposal,
    saskPooledCorpus,
    saskWfcDomains,
    saskLogicalJournal,
    saskPerformedJournal,
    saskRenderedStems
  );

  TSourceActivityOrigin = (
    saoRecordedRuntime,
    saoRecomputedFromSource,
    saoSyntheticFixture,
    saoMissingUnrecorded
  );

  TSourceActivityStringArray = array of String;
  TSourceActivityInt64Array = array of Int64;

  { Strictly accounted per-role activity summary at one pipeline boundary.
    Invariant: AttackCells + HoldCells + RestCells + WeakUncertainCells +
               UnknownMissingCells + UnrecordedCells = TotalCells.
    EmittedAttackCells and EmittedHoldCells retain the raw emitted grid/journal
    actions even when the evidence state is resWeakUncertain (for example,
    WeakLowBand bass or spectral-only lead proposals). }
  TRoleActivityCounts = record
    Role: TSourceActivityRole;
    Origin: TSourceActivityOrigin;
    TotalCells: Int64;
    AttackCells: Int64;
    HoldCells: Int64;
    RestCells: Int64;
    WeakUncertainCells: Int64;
    UnknownMissingCells: Int64;
    UnrecordedCells: Int64;
    EmittedAttackCells: Int64;
    EmittedHoldCells: Int64;
    PeriodicPitchCells: Int64;
    SpectralPitchCells: Int64;
    MovingEstimatePitchCells: Int64;
    SilentMixCells: Int64;
    TotalFrames: Int64;
    ActiveFrames: Int64;
    RestFrames: Int64;
    HoldFrames: Int64;
    MeanVelocity: Double;
    MeanRmsDb: Double;
    ActiveRatio01: Double;
    EmittedActiveRatio01: Double;
    AttackRatePerBar: Double;
    RestRatio01: Double;
    HoldRatio01: Double;
    WeakRatio01: Double;
    DeliberateSilence: Boolean;
    PerformerSuppressedAttacks: Int64;
    PerformerRetentionRatio01: Double;
    { Diagnostic-only exact onset correspondence between logical and performed
      decision journals (never drives musical generation or hit quotas). }
    AttackStartFrames: TSourceActivityInt64Array;
    HasOnsetCorrespondence: Boolean;
    MatchedOnsetsExactOr50ms: Int64;
    MovedOnsetHits: Int64;
    SuppressedPlannedHits: Int64;
    AddedPerformedHits: Int64;
    PlannedOnsetRetention01: Double;
    MixerMuted: Boolean;
    MixerLevelPct: Integer;
    SuppressionCause: String;
    Notes: String;
  end;

  TRoleCellActivity = record
    CellIndex: Int64;
    BarIndex: Int64;
    StepInBar: Integer;
    SourceId: String;
    SampleRate: Integer;
    Weight: Double;
    StartFrame: Int64;
    EndFrame: Int64;
    PitchOrigin: TMusicalProposalPitchOrigin;
    WeakLowBand: Boolean;
    BackingBreak: Boolean;
    Origin: TSourceActivityOrigin;
    States: array[TSourceActivityRole] of TRoleEvidenceState;
    Pitches: array[0..2] of Integer;
    Velocities: array[TSourceActivityRole] of Integer;
    OnsetOffsets: array[TSourceActivityRole] of Int64;
    GateFrames: array[TSourceActivityRole] of Int64;
  end;
  TRoleCellActivities = array of TRoleCellActivity;

  TSourceActivityWindow = record
    SourceId: String;
    SampleRate: Integer;
    StartFrame: Int64;
    EndFrame: Int64;
    Weight: Double;
    BarCount: Integer;
    CellCount: Int64;
  end;
  TSourceActivityWindows = array of TSourceActivityWindow;

  TSourceActivityStage = record
    Kind: TSourceActivityStageKind;
    StageName: String;
    Available: Boolean;
    Origin: TSourceActivityOrigin;
    SampleRate: Integer;
    SourceId: String;
    StartFrame: Int64;
    EndFrame: Int64;
    Weight: Double;
    BarCount: Integer;
    CellCount: Int64;
    Roles: array[TSourceActivityRole] of TRoleActivityCounts;
    Windows: TSourceActivityWindows;
    Timeline: TRoleCellActivities;
    MissingFields: TSourceActivityStringArray;
    Details: String;
  end;
  TSourceActivityStages = array of TSourceActivityStage;

  TRoleDivergence = record
    Role: TSourceActivityRole;
    Detected: Boolean;
    FromStage: TSourceActivityStageKind;
    ToStage: TSourceActivityStageKind;
    DivergenceKind: String;
    FromMetric: Double;
    ToMetric: Double;
    Summary: String;
  end;

  TSourceActivityReport = record
    Valid: Boolean;
    LabelText: String;
    Stages: TSourceActivityStages;
    Divergences: array[TSourceActivityRole] of TRoleDivergence;
    MissingFields: TSourceActivityStringArray;
    Summary: String;
  end;

function SourceActivityRoleKey(const ARole: TSourceActivityRole): String;
function RoleEvidenceStateKey(const AState: TRoleEvidenceState): String;
function SourceActivityStageKey(const AKind: TSourceActivityStageKind): String;
function SourceActivityOriginKey(const AOrigin: TSourceActivityOrigin): String;

function EmptyRoleActivityCounts(const ARole: TSourceActivityRole;
  const AOrigin: TSourceActivityOrigin): TRoleActivityCounts;
function EmptySourceActivityStage(const AKind: TSourceActivityStageKind;
  const AOrigin: TSourceActivityOrigin): TSourceActivityStage;
procedure FinalizeRoleActivityCounts(var ACounts: TRoleActivityCounts;
  const AVelocitySum: Double; const AVelocitySamples: Int64;
  const ABarFrames: Double = 0.0);
procedure AddStageMissingField(var AStage: TSourceActivityStage; const AField: String);

{ Pure read-only analyzer over a proposed musical grid. Preserves source frame
  coordinates from CellOffsets + SourceOffset when available; reports
  proposal.cell_offsets in MissingFields when absent rather than fabricating. }
function AnalyzeProposalGridActivity(const AGrid: TProposedMusicalGrid;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AIncludeTimeline: Boolean = False;
  const AKitEligible: Boolean = True): TSourceActivityStage;

{ Merges consecutive window-level proposal stages (preserving exact totals,
  frame bounds, missing fields, and optional timelines). }
function MergeProposalActivityStages(const AStages: array of TSourceActivityStage;
  const AOrigin: TSourceActivityOrigin): TSourceActivityStage;

{ Pure read-only analyzer over pooled production corpus drum/bass/chord
  patterns and learned lead motifs. Distinguishes empty/missing corpora and
  KitUnknown from measured rests. }
function AnalyzeProductionCorpusActivity(const ACorpus: TLearnedProductionCorpus;
  const AMotifs: TLearnedMotifBank;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AProfileValid: Boolean = False;
  const ADrumPresence01: Double = -1.0): TSourceActivityStage;

{ Pure read-only analyzer over logical or performed TMusicDecisionChunks.
  Supports optional [AWindowStartFrame, AWindowEndFrame) cue slicing and an
  optional shared frame-range bar clock (ASharedBarCount / ASharedBarFrames /
  ABarStarts) so performed sub-cell events map onto the exact same bar grid
  as logical_journal. }
function AnalyzeDecisionChunksActivity(const AChunks: TMusicDecisionChunks;
  const AStageKind: TSourceActivityStageKind; const ASampleRate: Integer;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AIncludeTimeline: Boolean = False;
  const AWindowStartFrame: Int64 = -1;
  const AWindowEndFrame: Int64 = -1;
  const ASharedBarCount: Integer = 0;
  const ASharedBarFrames: Double = 0.0;
  const ABarStarts: TSourceActivityInt64Array = nil): TSourceActivityStage;

{ Pure read-only RMS/onset activity analyzer over a single rendered stem clip. }
function AnalyzeStemClipActivity(const AClip: TAudioClip;
  const ARole: TSourceActivityRole; const ACellFrames: Integer;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AWindowStartFrame: Int64 = 0;
  const AWindowEndFrame: Int64 = -1): TRoleActivityCounts;

{ Pure read-only stem stage analyzer for all 6 role clips (Bass..Hat). }
function AnalyzeStemClipsActivity(const AClips: array of TAudioClip;
  const ACellFrames: Integer;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AWindowStartFrame: Int64 = 0;
  const AWindowEndFrame: Int64 = -1): TSourceActivityStage;

{ Detects earliest per-role boundary divergence across available stages without
  fabricating evidence for unavailable stages. }
function BuildSourceActivityReport(const ALabel: String;
  const AStages: array of TSourceActivityStage): TSourceActivityReport;

function EncodeSourceActivityStageJSON(const AStage: TSourceActivityStage): TJSONObject;
function DecodeSourceActivityStageJSON(const AObj: TJSONObject): TSourceActivityStage;
function EncodeSourceActivityReportJSON(const AReport: TSourceActivityReport): TJSONObject;
function FormatSourceActivityReportText(const AReport: TSourceActivityReport): String;

implementation

uses
  Math,
  SysUtils;

const
  CStemSilenceDb = -52.0;
  CStemAttackJumpDb = 6.0;
  CMinRmsFloor = 1.0e-9;

function SourceActivityRoleKey(const ARole: TSourceActivityRole): String;
begin
  case ARole of
    sarBass: Result := 'bass';
    sarHarmony: Result := 'harmony';
    sarLead: Result := 'lead';
    sarKick: Result := 'kick';
    sarSnare: Result := 'snare';
    sarHat: Result := 'hat';
  else
    Result := 'unknown';
  end;
end;

function RoleEvidenceStateKey(const AState: TRoleEvidenceState): String;
begin
  case AState of
    resMeasuredAttack: Result := 'measured_attack';
    resMeasuredHold: Result := 'measured_hold';
    resMeasuredRest: Result := 'measured_rest';
    resWeakUncertain: Result := 'weak_uncertain';
    resUnknownMissing: Result := 'unknown_missing';
    resUnrecorded: Result := 'unrecorded';
  else
    Result := 'unknown';
  end;
end;

function SourceActivityStageKey(const AKind: TSourceActivityStageKind): String;
begin
  case AKind of
    saskProposal: Result := 'proposal';
    saskPooledCorpus: Result := 'pooled_corpus';
    saskWfcDomains: Result := 'wfc_domains';
    saskLogicalJournal: Result := 'logical_journal';
    saskPerformedJournal: Result := 'performed_journal';
    saskRenderedStems: Result := 'rendered_stems';
  else
    Result := 'unknown';
  end;
end;

function SourceActivityOriginKey(const AOrigin: TSourceActivityOrigin): String;
begin
  case AOrigin of
    saoRecordedRuntime: Result := 'recorded_runtime';
    saoRecomputedFromSource: Result := 'recomputed_from_source';
    saoSyntheticFixture: Result := 'synthetic_fixture';
    saoMissingUnrecorded: Result := 'missing_unrecorded';
  else
    Result := 'unknown';
  end;
end;

function EmptyRoleActivityCounts(const ARole: TSourceActivityRole;
  const AOrigin: TSourceActivityOrigin): TRoleActivityCounts;
begin
  Result := Default(TRoleActivityCounts);
  Result.Role := ARole;
  Result.Origin := AOrigin;
  Result.MeanRmsDb := -120.0;
  Result.PerformerRetentionRatio01 := -1.0;
  Result.PlannedOnsetRetention01 := -1.0;
  Result.MixerLevelPct := -1;
end;

function EmptySourceActivityStage(const AKind: TSourceActivityStageKind;
  const AOrigin: TSourceActivityOrigin): TSourceActivityStage;
var
  R: TSourceActivityRole;
begin
  Result := Default(TSourceActivityStage);
  Result.Kind := AKind;
  Result.StageName := SourceActivityStageKey(AKind);
  Result.Origin := AOrigin;
  Result.Available := False;
  Result.Weight := 1.0;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    Result.Roles[R] := EmptyRoleActivityCounts(R, AOrigin);
end;

procedure AddUniqueString(var AItems: TSourceActivityStringArray; const AValue: String);
var
  I, N: Integer;
begin
  if AValue = '' then Exit;
  for I := 0 to High(AItems) do
    if AItems[I] = AValue then Exit;
  N := Length(AItems);
  SetLength(AItems, N + 1);
  AItems[N] := AValue;
end;

procedure AddStageMissingField(var AStage: TSourceActivityStage; const AField: String);
begin
  AddUniqueString(AStage.MissingFields, AField);
end;

procedure FinalizeRoleActivityCounts(var ACounts: TRoleActivityCounts;
  const AVelocitySum: Double; const AVelocitySamples: Int64;
  const ABarFrames: Double);
var
  LKnownCells: Int64;
  LObservedBars: Double;
begin
  ACounts.TotalCells :=
    ACounts.AttackCells + ACounts.HoldCells + ACounts.RestCells +
    ACounts.WeakUncertainCells + ACounts.UnknownMissingCells + ACounts.UnrecordedCells;
  if AVelocitySamples > 0 then
    ACounts.MeanVelocity := AVelocitySum / ToFloat64(AVelocitySamples)
  else
    ACounts.MeanVelocity := 0.0;

  LKnownCells := ACounts.AttackCells + ACounts.HoldCells + ACounts.RestCells +
    ACounts.WeakUncertainCells;

  if ACounts.TotalFrames > 0 then
  begin
    ACounts.ActiveRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.ActiveFrames) / ToFloat64(ACounts.TotalFrames)));
    ACounts.RestRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.RestFrames) / ToFloat64(ACounts.TotalFrames)));
    ACounts.HoldRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.HoldFrames) / ToFloat64(ACounts.TotalFrames)));
  end
  else if LKnownCells > 0 then
  begin
    ACounts.ActiveRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.AttackCells + ACounts.HoldCells) / ToFloat64(LKnownCells)));
    ACounts.RestRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.RestCells) / ToFloat64(LKnownCells)));
    ACounts.HoldRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.HoldCells) / ToFloat64(LKnownCells)));
  end
  else
  begin
    ACounts.ActiveRatio01 := 0.0;
    ACounts.RestRatio01 := 0.0;
    ACounts.HoldRatio01 := 0.0;
  end;

  if LKnownCells > 0 then
  begin
    ACounts.EmittedActiveRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.EmittedAttackCells + ACounts.EmittedHoldCells) / ToFloat64(LKnownCells)));
    ACounts.WeakRatio01 := Max(0.0, Min(1.0,
      ToFloat64(ACounts.WeakUncertainCells) / ToFloat64(LKnownCells)));
    if (ACounts.AttackCells = 0) and (ACounts.HoldCells = 0) and
       (ACounts.WeakUncertainCells = 0) and (ACounts.UnknownMissingCells = 0) and
       (ACounts.UnrecordedCells = 0) and (ACounts.RestCells = ACounts.TotalCells) then
      ACounts.DeliberateSilence := True;
  end
  else
  begin
    ACounts.EmittedActiveRatio01 := ACounts.ActiveRatio01;
    ACounts.WeakRatio01 := 0.0;
  end;

  if (ABarFrames > 1.0) and (ACounts.TotalFrames > 0) then
  begin
    LObservedBars := ToFloat64(ACounts.TotalFrames) / ABarFrames;
    if LObservedBars > 0.0 then
      ACounts.AttackRatePerBar := ToFloat64(ACounts.EmittedAttackCells) / LObservedBars
    else
      ACounts.AttackRatePerBar := 0.0;
  end
  else if LKnownCells > 0 then
    ACounts.AttackRatePerBar := (ToFloat64(ACounts.EmittedAttackCells) * 8.0) / ToFloat64(LKnownCells)
  else
    ACounts.AttackRatePerBar := 0.0;
end;

function VoiceMeanVelocity(const AVoice: TChordVoice): Integer;
var
  I, LSum: Integer;
begin
  if Length(AVoice.Tones) = 0 then Exit(0);
  LSum := 0;
  for I := 0 to High(AVoice.Tones) do
    Inc(LSum, AVoice.Tones[I].Velocity);
  Result := LSum div Length(AVoice.Tones);
end;

function AnalyzeProposalGridActivity(const AGrid: TProposedMusicalGrid;
  const AOrigin: TSourceActivityOrigin; const AIncludeTimeline: Boolean;
  const AKitEligible: Boolean): TSourceActivityStage;
var
  C, N, K, LV, LPitch: Integer;
  R: TSourceActivityRole;
  LHasOffsets, LKnownCell, LWeakLow, LBreak: Boolean;
  LPOrigin: TMusicalProposalPitchOrigin;
  LStartF, LEndF, LStepFrames, LDurF: Int64;
  LVelSum: array[TSourceActivityRole] of Double;
  LVelCnt: array[TSourceActivityRole] of Int64;
  LFrame: TChordFrame;
  LVoice: TChordVoice;
  LState: TRoleEvidenceState;
  LBarFrames: Double;
begin
  Result := EmptySourceActivityStage(saskProposal, AOrigin);
  Result.SampleRate := AGrid.SampleRate;
  Result.SourceId := AGrid.SourceId;
  Result.StartFrame := AGrid.SourceOffset;
  Result.EndFrame := AGrid.SourceOffset + Int64(Max(0, AGrid.SourceFrames));

  N := Length(AGrid.Frames);
  if N <= 0 then
  begin
    AddStageMissingField(Result, 'proposal.frames');
    Exit;
  end;

  Result.Available := True;
  Result.CellCount := N;
  Result.BarCount := N div 8;

  LHasOffsets := Length(AGrid.CellOffsets) >= N + 1;
  if not LHasOffsets then
    AddStageMissingField(Result, 'proposal.cell_offsets');
  if Length(AGrid.Known) < N then
    AddStageMissingField(Result, 'proposal.known');
  if Length(AGrid.PitchOrigins) < N then
    AddStageMissingField(Result, 'proposal.pitch_origins');
  if Length(AGrid.Drums) < N then
    AddStageMissingField(Result, 'proposal.drums');
  if not AKitEligible then
    AddStageMissingField(Result, 'proposal.kit_ineligible_window');

  if (AGrid.SampleRate > 0) and (AGrid.TempoMicroseconds > 0) then
    LStepFrames := Max(Int64(1), Round((ToFloat64(AGrid.SampleRate) * ToFloat64(AGrid.TempoMicroseconds)) / 2000000.0))
  else
    LStepFrames := Max(Int64(1), Int64(Max(1, AGrid.SourceFrames)) div Int64(N));
  LBarFrames := ToFloat64(LStepFrames) * 8.0;

  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LVelSum[R] := 0.0;
    LVelCnt[R] := 0;
  end;

  if AIncludeTimeline then
    SetLength(Result.Timeline, N);

  for C := 0 to N - 1 do
  begin
    if LHasOffsets then
    begin
      LStartF := AGrid.SourceOffset + AGrid.CellOffsets[C];
      LEndF := AGrid.SourceOffset + AGrid.CellOffsets[C + 1];
    end
    else
    begin
      LStartF := AGrid.SourceOffset + Int64(C) * LStepFrames;
      LEndF := LStartF + LStepFrames;
    end;
    LDurF := Max(Int64(0), LEndF - LStartF);

    if C < Length(AGrid.Known) then
      LKnownCell := AGrid.Known[C]
    else
      LKnownCell := True;

    if C < Length(AGrid.PitchOrigins) then
      LPOrigin := AGrid.PitchOrigins[C]
    else
      LPOrigin := mppUnknown;

    LWeakLow := (C < Length(AGrid.WeakLowBand)) and AGrid.WeakLowBand[C];
    LBreak := (C < Length(AGrid.BackingBreaks)) and AGrid.BackingBreaks[C];

    if AIncludeTimeline then
    begin
      Result.Timeline[C] := Default(TRoleCellActivity);
      Result.Timeline[C].CellIndex := C;
      Result.Timeline[C].BarIndex := C div 8;
      Result.Timeline[C].StepInBar := C mod 8;
      Result.Timeline[C].SourceId := AGrid.SourceId;
      Result.Timeline[C].SampleRate := AGrid.SampleRate;
      Result.Timeline[C].Weight := Result.Weight;
      Result.Timeline[C].StartFrame := LStartF;
      Result.Timeline[C].EndFrame := LEndF;
      Result.Timeline[C].PitchOrigin := LPOrigin;
      Result.Timeline[C].WeakLowBand := LWeakLow;
      Result.Timeline[C].BackingBreak := LBreak;
      Result.Timeline[C].Origin := AOrigin;
    end;

    LFrame := AGrid.Frames[C];

    { Pitched voices: 0=Bass, 1=Harmony, 2=Lead }
    for K := 0 to 2 do
    begin
      R := TSourceActivityRole(K);
      LV := 0;
      LPitch := 0;

      if not LKnownCell then
      begin
        LState := resUnknownMissing;
        Inc(Result.Roles[R].UnknownMissingCells);
      end
      else if LPOrigin = mppSilence then
      begin
        LState := resMeasuredRest;
        Inc(Result.Roles[R].RestCells);
        Inc(Result.Roles[R].SilentMixCells);
        Inc(Result.Roles[R].TotalFrames, LDurF);
        Inc(Result.Roles[R].RestFrames, LDurF);
      end
      else if (K >= Length(LFrame)) or (LFrame[K].Action = caRest) or (Length(LFrame[K].Tones) = 0) then
      begin
        LState := resMeasuredRest;
        Inc(Result.Roles[R].RestCells);
        Inc(Result.Roles[R].TotalFrames, LDurF);
        Inc(Result.Roles[R].RestFrames, LDurF);
      end
      else
      begin
        LVoice := LFrame[K];
        LV := VoiceMeanVelocity(LVoice);
        LPitch := LVoice.Tones[0].Pitch;
        if LV > 0 then
        begin
          LVelSum[R] := LVelSum[R] + ToFloat64(LV);
          Inc(LVelCnt[R]);
        end;
        if LPOrigin = mppPeriodic then
          Inc(Result.Roles[R].PeriodicPitchCells)
        else if LPOrigin = mppSpectral then
          Inc(Result.Roles[R].SpectralPitchCells)
        else if LPOrigin = mppMovingEstimate then
          Inc(Result.Roles[R].MovingEstimatePitchCells);

        if LVoice.Action = caAttack then
          Inc(Result.Roles[R].EmittedAttackCells)
        else
          Inc(Result.Roles[R].EmittedHoldCells);

        Inc(Result.Roles[R].TotalFrames, LDurF);
        if ((R = sarBass) and LWeakLow) or
           ((R = sarLead) and (LPOrigin in [mppSpectral, mppMovingEstimate])) then
        begin
          LState := resWeakUncertain;
          Inc(Result.Roles[R].WeakUncertainCells);
          Inc(Result.Roles[R].ActiveFrames, LDurF);
          if LVoice.Action = caHold then
            Inc(Result.Roles[R].HoldFrames, LDurF);
        end
        else if LVoice.Action = caAttack then
        begin
          LState := resMeasuredAttack;
          Inc(Result.Roles[R].AttackCells);
          Inc(Result.Roles[R].ActiveFrames, LDurF);
        end
        else
        begin
          LState := resMeasuredHold;
          Inc(Result.Roles[R].HoldCells);
          Inc(Result.Roles[R].ActiveFrames, LDurF);
          Inc(Result.Roles[R].HoldFrames, LDurF);
        end;
      end;

      if AIncludeTimeline then
      begin
        Result.Timeline[C].States[R] := LState;
        Result.Timeline[C].Pitches[K] := LPitch;
        Result.Timeline[C].Velocities[R] := LV;
      end;
    end;

    { Percussion roles: 0=Kick, 1=Snare, 2=Hat }
    for K := 0 to 2 do
    begin
      R := TSourceActivityRole(3 + K);
      LV := 0;
      if (not AKitEligible) or (C >= Length(AGrid.Drums)) then
      begin
        LState := resUnknownMissing;
        Inc(Result.Roles[R].UnknownMissingCells);
      end
      else
      begin
        Inc(Result.Roles[R].TotalFrames, LDurF);
        LV := AGrid.Drums[C][K];
        if LV > 0 then
        begin
          LState := resMeasuredAttack;
          Inc(Result.Roles[R].AttackCells);
          Inc(Result.Roles[R].EmittedAttackCells);
          Inc(Result.Roles[R].ActiveFrames, LDurF);
          LVelSum[R] := LVelSum[R] + ToFloat64(LV);
          Inc(LVelCnt[R]);
        end
        else
        begin
          LState := resMeasuredRest;
          Inc(Result.Roles[R].RestCells);
          Inc(Result.Roles[R].RestFrames, LDurF);
          if LPOrigin = mppSilence then
            Inc(Result.Roles[R].SilentMixCells);
        end;
      end;
      if AIncludeTimeline then
      begin
        Result.Timeline[C].States[R] := LState;
        Result.Timeline[C].Velocities[R] := LV;
      end;
    end;
  end;

  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    FinalizeRoleActivityCounts(Result.Roles[R], LVelSum[R], LVelCnt[R], LBarFrames);

  SetLength(Result.Windows, 1);
  Result.Windows[0].SourceId := Result.SourceId;
  Result.Windows[0].SampleRate := Result.SampleRate;
  Result.Windows[0].StartFrame := Result.StartFrame;
  Result.Windows[0].EndFrame := Result.EndFrame;
  Result.Windows[0].Weight := Result.Weight;
  Result.Windows[0].BarCount := Result.BarCount;
  Result.Windows[0].CellCount := Result.CellCount;

  Result.Details := Format('policy=%s tempo_us=%d cells=%d bars=%d kit_eligible=%s',
    [AGrid.Policy, AGrid.TempoMicroseconds, N, Result.BarCount, BoolToStr(AKitEligible, True)]);
end;

function MergeProposalActivityStages(const AStages: array of TSourceActivityStage;
  const AOrigin: TSourceActivityOrigin): TSourceActivityStage;
var
  I, J, LTimelineLen, LOffset, LWinLen, LWinOff, LDistinctSources: Integer;
  R: TSourceActivityRole;
  LVelSum: array[TSourceActivityRole] of Double;
  LVelCnt: array[TSourceActivityRole] of Int64;
  LActiveCnt: Int64;
  LFirst, LMultiSource, LMultiRate, LHasNonUniformW: Boolean;
  LFirstW, LStageW, LTotalW, LKnownF: Double;
  LWKnown, LWActive, LWEmitted, LWRest, LWHold, LWWeak, LWAtkRateNum: array[TSourceActivityRole] of Double;
  LSeenSources: TSourceActivityStringArray;
begin
  Result := EmptySourceActivityStage(saskProposal, AOrigin);
  LFirst := True;
  LMultiSource := False;
  LMultiRate := False;
  LTimelineLen := 0;
  LWinLen := 0;
  LTotalW := 0.0;
  LFirstW := -1.0;
  LHasNonUniformW := False;
  LSeenSources := nil;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LVelSum[R] := 0.0;
    LVelCnt[R] := 0;
    LWKnown[R] := 0.0;
    LWActive[R] := 0.0;
    LWEmitted[R] := 0.0;
    LWRest[R] := 0.0;
    LWHold[R] := 0.0;
    LWWeak[R] := 0.0;
    LWAtkRateNum[R] := 0.0;
  end;

  for I := 0 to High(AStages) do
  begin
    if not AStages[I].Available then
    begin
      for J := 0 to High(AStages[I].MissingFields) do
        AddStageMissingField(Result, AStages[I].MissingFields[J]);
      Continue;
    end;
    Result.Available := True;
    LStageW := AStages[I].Weight;
    if LStageW <= 0.0 then LStageW := 1.0;
    if LFirstW < 0.0 then LFirstW := LStageW
    else if Abs(LStageW - LFirstW) > 1e-6 then LHasNonUniformW := True;
    LTotalW := LTotalW + LStageW;
    if Length(AStages[I].Windows) > 0 then
    begin
      Inc(LWinLen, Length(AStages[I].Windows));
      for J := 0 to High(AStages[I].Windows) do
        AddUniqueString(LSeenSources, AStages[I].Windows[J].SourceId);
    end
    else
    begin
      Inc(LWinLen);
      AddUniqueString(LSeenSources, AStages[I].SourceId);
    end;

    if LFirst then
    begin
      Result.SampleRate := AStages[I].SampleRate;
      Result.SourceId := AStages[I].SourceId;
      Result.StartFrame := AStages[I].StartFrame;
      Result.EndFrame := AStages[I].EndFrame;
      LFirst := False;
    end
    else
    begin
      if (AStages[I].SourceId <> '') and (Result.SourceId <> '') and (AStages[I].SourceId <> Result.SourceId) then
        LMultiSource := True;
      if (AStages[I].SampleRate > 0) and (Result.SampleRate > 0) and (AStages[I].SampleRate <> Result.SampleRate) then
        LMultiRate := True;
      if not LMultiSource then
      begin
        if AStages[I].StartFrame < Result.StartFrame then
          Result.StartFrame := AStages[I].StartFrame;
        if AStages[I].EndFrame > Result.EndFrame then
          Result.EndFrame := AStages[I].EndFrame;
      end;
    end;
    Inc(Result.BarCount, AStages[I].BarCount);
    Inc(Result.CellCount, AStages[I].CellCount);
    Inc(LTimelineLen, Length(AStages[I].Timeline));
    for J := 0 to High(AStages[I].MissingFields) do
      AddStageMissingField(Result, AStages[I].MissingFields[J]);

    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      Inc(Result.Roles[R].AttackCells, AStages[I].Roles[R].AttackCells);
      Inc(Result.Roles[R].HoldCells, AStages[I].Roles[R].HoldCells);
      Inc(Result.Roles[R].RestCells, AStages[I].Roles[R].RestCells);
      Inc(Result.Roles[R].WeakUncertainCells, AStages[I].Roles[R].WeakUncertainCells);
      Inc(Result.Roles[R].UnknownMissingCells, AStages[I].Roles[R].UnknownMissingCells);
      Inc(Result.Roles[R].UnrecordedCells, AStages[I].Roles[R].UnrecordedCells);
      Inc(Result.Roles[R].EmittedAttackCells, AStages[I].Roles[R].EmittedAttackCells);
      Inc(Result.Roles[R].EmittedHoldCells, AStages[I].Roles[R].EmittedHoldCells);
      Inc(Result.Roles[R].PeriodicPitchCells, AStages[I].Roles[R].PeriodicPitchCells);
      Inc(Result.Roles[R].SpectralPitchCells, AStages[I].Roles[R].SpectralPitchCells);
      Inc(Result.Roles[R].MovingEstimatePitchCells, AStages[I].Roles[R].MovingEstimatePitchCells);
      Inc(Result.Roles[R].SilentMixCells, AStages[I].Roles[R].SilentMixCells);
      Inc(Result.Roles[R].TotalFrames, AStages[I].Roles[R].TotalFrames);
      Inc(Result.Roles[R].ActiveFrames, AStages[I].Roles[R].ActiveFrames);
      Inc(Result.Roles[R].RestFrames, AStages[I].Roles[R].RestFrames);
      Inc(Result.Roles[R].HoldFrames, AStages[I].Roles[R].HoldFrames);

      LActiveCnt := AStages[I].Roles[R].EmittedAttackCells + AStages[I].Roles[R].EmittedHoldCells;
      if (LActiveCnt > 0) and (AStages[I].Roles[R].MeanVelocity > 0.0) then
      begin
        LVelSum[R] := LVelSum[R] + AStages[I].Roles[R].MeanVelocity * ToFloat64(LActiveCnt);
        Inc(LVelCnt[R], LActiveCnt);
      end;
      LKnownF := ToFloat64(AStages[I].Roles[R].AttackCells + AStages[I].Roles[R].HoldCells +
        AStages[I].Roles[R].RestCells + AStages[I].Roles[R].WeakUncertainCells);
      if LKnownF > 0.0 then
      begin
        LWKnown[R] := LWKnown[R] + LStageW * LKnownF;
        LWActive[R] := LWActive[R] + LStageW * LKnownF * AStages[I].Roles[R].ActiveRatio01;
        LWEmitted[R] := LWEmitted[R] + LStageW * LKnownF * AStages[I].Roles[R].EmittedActiveRatio01;
        LWRest[R] := LWRest[R] + LStageW * LKnownF * AStages[I].Roles[R].RestRatio01;
        LWHold[R] := LWHold[R] + LStageW * LKnownF * AStages[I].Roles[R].HoldRatio01;
        LWWeak[R] := LWWeak[R] + LStageW * LKnownF * AStages[I].Roles[R].WeakRatio01;
        LWAtkRateNum[R] := LWAtkRateNum[R] + LStageW * LKnownF * AStages[I].Roles[R].AttackRatePerBar;
      end;
    end;
  end;

  if LTotalW > 0.0 then
    Result.Weight := LTotalW;
  LDistinctSources := Length(LSeenSources);
  if (LDistinctSources > 1) or LMultiSource then
  begin
    Result.SourceId := Format('multi_source(%d)', [Max(2, LDistinctSources)]);
    if LMultiRate then Result.SampleRate := 0;
  end;

  if LWinLen > 0 then
  begin
    SetLength(Result.Windows, LWinLen);
    LWinOff := 0;
    for I := 0 to High(AStages) do
    begin
      if not AStages[I].Available then Continue;
      LStageW := AStages[I].Weight;
      if LStageW <= 0.0 then LStageW := 1.0;
      if Length(AStages[I].Windows) > 0 then
      begin
        for J := 0 to High(AStages[I].Windows) do
        begin
          Result.Windows[LWinOff] := AStages[I].Windows[J];
          if Result.Windows[LWinOff].Weight <= 0.0 then
            Result.Windows[LWinOff].Weight := LStageW;
          Inc(LWinOff);
        end;
      end
      else
      begin
        Result.Windows[LWinOff].SourceId := AStages[I].SourceId;
        Result.Windows[LWinOff].SampleRate := AStages[I].SampleRate;
        Result.Windows[LWinOff].StartFrame := AStages[I].StartFrame;
        Result.Windows[LWinOff].EndFrame := AStages[I].EndFrame;
        Result.Windows[LWinOff].Weight := LStageW;
        Result.Windows[LWinOff].BarCount := AStages[I].BarCount;
        Result.Windows[LWinOff].CellCount := AStages[I].CellCount;
        Inc(LWinOff);
      end;
    end;
    SetLength(Result.Windows, LWinOff);
  end;

  if LTimelineLen > 0 then
  begin
    SetLength(Result.Timeline, LTimelineLen);
    LOffset := 0;
    for I := 0 to High(AStages) do
    begin
      LStageW := AStages[I].Weight;
      if LStageW <= 0.0 then LStageW := 1.0;
      for J := 0 to High(AStages[I].Timeline) do
      begin
        Result.Timeline[LOffset] := AStages[I].Timeline[J];
        if Result.Timeline[LOffset].SourceId = '' then
          Result.Timeline[LOffset].SourceId := AStages[I].SourceId;
        if Result.Timeline[LOffset].SampleRate <= 0 then
          Result.Timeline[LOffset].SampleRate := AStages[I].SampleRate;
        if (Result.Timeline[LOffset].Weight <= 0.0) or
           ((Abs(Result.Timeline[LOffset].Weight - 1.0) < 1e-9) and (Abs(LStageW - 1.0) > 1e-9)) then
          Result.Timeline[LOffset].Weight := LStageW;
        Result.Timeline[LOffset].CellIndex := LOffset;
        Result.Timeline[LOffset].BarIndex := LOffset div 8;
        Result.Timeline[LOffset].StepInBar := LOffset mod 8;
        Inc(LOffset);
      end;
    end;
  end;

  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    FinalizeRoleActivityCounts(Result.Roles[R], LVelSum[R], LVelCnt[R], 0.0);
    if LHasNonUniformW and (LWKnown[R] > 0.0) then
    begin
      Result.Roles[R].ActiveRatio01 := LWActive[R] / LWKnown[R];
      Result.Roles[R].EmittedActiveRatio01 := LWEmitted[R] / LWKnown[R];
      Result.Roles[R].RestRatio01 := LWRest[R] / LWKnown[R];
      Result.Roles[R].HoldRatio01 := LWHold[R] / LWKnown[R];
      Result.Roles[R].WeakRatio01 := LWWeak[R] / LWKnown[R];
      Result.Roles[R].AttackRatePerBar := LWAtkRateNum[R] / LWKnown[R];
    end;
  end;

  Result.Details := Format('merged_windows=%d distinct_sources=%d cells=%d bars=%d',
    [Length(Result.Windows), Max(1, LDistinctSources), Result.CellCount, Result.BarCount]);
end;

function AnalyzeProductionCorpusActivity(const ACorpus: TLearnedProductionCorpus;
  const AMotifs: TLearnedMotifBank;
  const AOrigin: TSourceActivityOrigin;
  const AProfileValid: Boolean;
  const ADrumPresence01: Double): TSourceActivityStage;
var
  P, S, K, M, LBassCode, LChordCode, LDrumVel: Integer;
  R: TSourceActivityRole;
  LBit: Byte;
  LPat: TLearnedDrumPattern;
  LMotif: TLearnedMotifItem;
  LVelSum: array[TSourceActivityRole] of Double;
  LVelCnt: array[TSourceActivityRole] of Int64;
  LTopTexIdx: Integer;
  LTopTexW: Double;
  LPatCount, LSparseDrumPats: Integer;
  LMeasuredDrumSilence: Boolean;
begin
  Result := EmptySourceActivityStage(saskPooledCorpus, AOrigin);
  if (not ACorpus.Valid) and (not AMotifs.Valid) then
  begin
    AddStageMissingField(Result, 'learned_style.production_corpus');
    AddStageMissingField(Result, 'learned_style.motif_bank');
    Exit;
  end;

  Result.Available := True;
  Result.BarCount := ACorpus.SourceBarCount;
  LMeasuredDrumSilence := AProfileValid and (ADrumPresence01 >= 0.0) and
    (ADrumPresence01 < 0.20) and (ACorpus.AvgDrumHits <= 0.01);
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LVelSum[R] := 0.0;
    LVelCnt[R] := 0;
  end;

  LPatCount := Length(ACorpus.DrumPatterns);
  LSparseDrumPats := 0;
  if LPatCount = 0 then
  begin
    AddStageMissingField(Result, 'production_corpus.drum_patterns');
    { Honest accounting: mark unrecorded for pattern-derived steps, while
      retaining aggregate corpus averages in Notes. }
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
      if R <> sarLead then
        Result.Roles[R].UnrecordedCells := Max(Int64(0), Int64(ACorpus.SourceBarCount) * 8);
  end
  else
  begin
    Result.CellCount := Int64(LPatCount) * 8;
    for P := 0 to LPatCount - 1 do
    begin
      LPat := ACorpus.DrumPatterns[P];
      if (P = 0) and (LPat.Example.SampleRate > 0) then
      begin
        Result.SampleRate := LPat.Example.SampleRate;
        Result.SourceId := LPat.Example.SourceId;
        Result.StartFrame := LPat.Example.FirstFrame;
        Result.EndFrame := LPat.Example.EndFrame;
      end
      else if LPat.Example.EndFrame > Result.EndFrame then
        Result.EndFrame := LPat.Example.EndFrame;

      if (not LPat.KitUnknown) and (LPat.HitCount < 3) then
        Inc(LSparseDrumPats);

      for S := 0 to 7 do
      begin
        LBit := Byte(1 shl S);

        { Bass pocket }
        if (LPat.UnknownSteps and LBit) <> 0 then
          Inc(Result.Roles[sarBass].UnknownMissingCells)
        else if (LPat.SilentSteps and LBit) <> 0 then
        begin
          Inc(Result.Roles[sarBass].RestCells);
          Inc(Result.Roles[sarBass].SilentMixCells);
        end
        else if not LPat.HasBassPocket then
          Inc(Result.Roles[sarBass].UnrecordedCells)
        else
        begin
          LBassCode := LPat.BassSteps[S];
          if LBassCode = 0 then
            Inc(Result.Roles[sarBass].RestCells)
          else if LBassCode <= 127 then
          begin
            Inc(Result.Roles[sarBass].EmittedAttackCells);
            LVelSum[sarBass] := LVelSum[sarBass] + ToFloat64(LBassCode);
            Inc(LVelCnt[sarBass]);
            if (LPat.BassOptionalMask and LBit) <> 0 then
              Inc(Result.Roles[sarBass].WeakUncertainCells)
            else
              Inc(Result.Roles[sarBass].AttackCells);
          end
          else
          begin
            Inc(Result.Roles[sarBass].EmittedHoldCells);
            LVelSum[sarBass] := LVelSum[sarBass] + ToFloat64(LBassCode - 128);
            Inc(LVelCnt[sarBass]);
            if (LPat.BassOptionalMask and LBit) <> 0 then
              Inc(Result.Roles[sarBass].WeakUncertainCells)
            else
              Inc(Result.Roles[sarBass].HoldCells);
          end;
        end;

        { Harmony chord steps: 0=unknown, 1..127=attack, 128=hold; ChordRestMask/SilentSteps=rest }
        if (LPat.SilentSteps and LBit) <> 0 then
        begin
          Inc(Result.Roles[sarHarmony].RestCells);
          Inc(Result.Roles[sarHarmony].SilentMixCells);
        end
        else if (LPat.UnknownSteps and LBit) <> 0 then
          Inc(Result.Roles[sarHarmony].UnknownMissingCells)
        else if (LPat.ChordRestMask and LBit) <> 0 then
          Inc(Result.Roles[sarHarmony].RestCells)
        else
        begin
          LChordCode := LPat.ChordSteps[S];
          if LChordCode = 0 then
            Inc(Result.Roles[sarHarmony].UnknownMissingCells)
          else if LChordCode = 128 then
          begin
            Inc(Result.Roles[sarHarmony].HoldCells);
            Inc(Result.Roles[sarHarmony].EmittedHoldCells);
          end
          else
          begin
            Inc(Result.Roles[sarHarmony].AttackCells);
            Inc(Result.Roles[sarHarmony].EmittedAttackCells);
            LVelSum[sarHarmony] := LVelSum[sarHarmony] + ToFloat64(LChordCode);
            Inc(LVelCnt[sarHarmony]);
          end;
        end;

        { Drums: Kick=0, Snare=1, Hat=2 }
        for K := 0 to 2 do
        begin
          R := TSourceActivityRole(3 + K);
          if LPat.KitUnknown then
          begin
            if LMeasuredDrumSilence then
            begin
              Inc(Result.Roles[R].RestCells);
              Result.Roles[R].DeliberateSilence := True;
              if (LPat.SilentSteps and LBit) <> 0 then
                Inc(Result.Roles[R].SilentMixCells);
            end
            else
              Inc(Result.Roles[R].UnknownMissingCells);
          end
          else
          begin
            LDrumVel := LPat.Steps[K, S];
            if LDrumVel > 0 then
            begin
              Inc(Result.Roles[R].AttackCells);
              Inc(Result.Roles[R].EmittedAttackCells);
              LVelSum[R] := LVelSum[R] + ToFloat64(LDrumVel);
              Inc(LVelCnt[R]);
            end
            else
            begin
              Inc(Result.Roles[R].RestCells);
              if (LPat.SilentSteps and LBit) <> 0 then
                Inc(Result.Roles[R].SilentMixCells);
            end;
          end;
        end;
      end;
    end;
  end;

  { Lead pooled activity from MotifBank }
  if (not AMotifs.Valid) or (Length(AMotifs.Motifs) <= 0) then
  begin
    AddStageMissingField(Result, 'learned_style.motif_bank');
    Result.Roles[sarLead].UnrecordedCells := Max(Int64(0), Int64(ACorpus.SourceBarCount) * 8);
  end
  else
  begin
    for M := 0 to High(AMotifs.Motifs) do
    begin
      LMotif := AMotifs.Motifs[M];
      for S := 0 to 15 do
      begin
        case LMotif.Action[S] of
          lmsAttack:
            begin
              Inc(Result.Roles[sarLead].AttackCells);
              Inc(Result.Roles[sarLead].EmittedAttackCells);
              if LMotif.Accent[S] > 0 then
              begin
                LVelSum[sarLead] := LVelSum[sarLead] + ToFloat64(LMotif.Accent[S]);
                Inc(LVelCnt[sarLead]);
              end;
            end;
          lmsHold:
            begin
              Inc(Result.Roles[sarLead].HoldCells);
              Inc(Result.Roles[sarLead].EmittedHoldCells);
            end;
        else
          Inc(Result.Roles[sarLead].RestCells);
        end;
      end;
    end;
  end;

  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    FinalizeRoleActivityCounts(Result.Roles[R], LVelSum[R], LVelCnt[R], 0.0);

  Result.Roles[sarBass].Notes := Format('corpus_avg_bass_attacks=%.2f/bar', [ACorpus.AvgBassAttacks]);
  Result.Roles[sarHarmony].Notes := Format('corpus_avg_chord_attacks=%.2f/bar poly=%.2f',
    [ACorpus.AvgChordAttacks, ACorpus.AvgChordPolyphony]);
  Result.Roles[sarLead].Notes := Format('corpus_avg_lead_attacks=%.2f/bar motifs=%d',
    [ACorpus.AvgLeadAttacks, Length(AMotifs.Motifs)]);
  Result.Roles[sarKick].Notes := Format('corpus_avg_drum_hits=%.2f/bar retained_patterns=%d sparse_patterns=%d',
    [ACorpus.AvgDrumHits, LPatCount, LSparseDrumPats]);

  LTopTexIdx := 0;
  LTopTexW := -1.0;
  for K := 0 to StyleTexCount - 1 do
    if ACorpus.TexWeights[K] > LTopTexW then
    begin
      LTopTexW := ACorpus.TexWeights[K];
      LTopTexIdx := K;
    end;

  Result.Details := Format('source_bars=%d retained_patterns=%d sparse_drum_patterns=%d motifs=%d top_tex_idx=%d(%.2f) avg_bass=%.2f avg_chord=%.2f avg_lead=%.2f avg_drums=%.2f',
    [ACorpus.SourceBarCount, LPatCount, LSparseDrumPats, Length(AMotifs.Motifs),
     LTopTexIdx, Max(0.0, LTopTexW), ACorpus.AvgBassAttacks, ACorpus.AvgChordAttacks,
     ACorpus.AvgLeadAttacks, ACorpus.AvgDrumHits]);
end;

function AnalyzeDecisionChunksActivity(const AChunks: TMusicDecisionChunks;
  const AStageKind: TSourceActivityStageKind; const ASampleRate: Integer;
  const AOrigin: TSourceActivityOrigin; const AIncludeTimeline: Boolean;
  const AWindowStartFrame, AWindowEndFrame: Int64;
  const ASharedBarCount: Integer; const ASharedBarFrames: Double;
  const ABarStarts: TSourceActivityInt64Array): TSourceActivityStage;
var
  CI, I, K, LPartCount, LV, LPitch, LTimelineCap, LTimelineLen, LB, LMatchedBar, LAtkLen: Integer;
  R: TSourceActivityRole;
  LFramePos, LCellStart, LCellEnd, LOvStart, LOvEnd, LOvDur, LBarS, LBarE: Int64;
  LTotalMusicFrames, LCellCount: Int64;
  LVelSum: array[TSourceActivityRole] of Double;
  LVelCnt: array[TSourceActivityRole] of Int64;
  LCell: TMusicDecisionCell;
  LVoice: TChordVoice;
  LState: TRoleEvidenceState;
  LUseWindow: Boolean;
  LBarFrames: Double;
begin
  Result := EmptySourceActivityStage(AStageKind, AOrigin);
  Result.SampleRate := ASampleRate;
  if Length(AChunks) = 0 then
  begin
    AddStageMissingField(Result, SourceActivityStageKey(AStageKind) + '.chunks');
    Exit;
  end;

  LUseWindow := (AWindowStartFrame >= 0) and (AWindowEndFrame > AWindowStartFrame);
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LVelSum[R] := 0.0;
    LVelCnt[R] := 0;
  end;

  LTimelineCap := 0;
  if AIncludeTimeline then
  begin
    for CI := 0 to High(AChunks) do
      Inc(LTimelineCap, Length(AChunks[CI].Cells));
    SetLength(Result.Timeline, LTimelineCap);
  end;
  LTimelineLen := 0;

  LCellCount := 0;
  LTotalMusicFrames := 0;
  Result.StartFrame := AChunks[0].StartFrame;
  Result.EndFrame := AChunks[0].StartFrame;

  for CI := 0 to High(AChunks) do
  begin
    LFramePos := AChunks[CI].StartFrame;
    for I := 0 to High(AChunks[CI].Cells) do
    begin
      LCell := AChunks[CI].Cells[I];
      LCellStart := LFramePos;
      LCellEnd := LFramePos + Max(Int64(0), LCell.FrameCount);
      LFramePos := LCellEnd;

      if LUseWindow then
      begin
        LOvStart := Max(LCellStart, AWindowStartFrame);
        LOvEnd := Min(LCellEnd, AWindowEndFrame);
        if LOvEnd <= LOvStart then Continue;
        LOvDur := LOvEnd - LOvStart;
      end
      else
      begin
        LOvStart := LCellStart;
        LOvEnd := LCellEnd;
        LOvDur := Max(Int64(0), LCell.FrameCount);
      end;

      if LCellCount = 0 then
        Result.StartFrame := LOvStart;
      if LOvEnd > Result.EndFrame then
        Result.EndFrame := LOvEnd;

      Inc(LCellCount);
      Inc(LTotalMusicFrames, LOvDur);
      LPartCount := Length(LCell.Parts);

      if AIncludeTimeline and (LTimelineLen < Length(Result.Timeline)) then
      begin
        Result.Timeline[LTimelineLen] := Default(TRoleCellActivity);
        Result.Timeline[LTimelineLen].CellIndex := AChunks[CI].FirstCell + Int64(I);
        if Length(ABarStarts) >= 2 then
        begin
          LMatchedBar := 0;
          for LB := 0 to Length(ABarStarts) - 2 do
            if (LOvStart >= ABarStarts[LB]) and (LOvStart < ABarStarts[LB + 1]) then
            begin
              LMatchedBar := LB;
              Break;
            end
            else if LOvStart >= ABarStarts[LB] then
              LMatchedBar := LB;
          LBarS := ABarStarts[LMatchedBar];
          LBarE := ABarStarts[LMatchedBar + 1];
          Result.Timeline[LTimelineLen].BarIndex := LMatchedBar;
          if LBarE > LBarS then
            Result.Timeline[LTimelineLen].StepInBar := Max(0, Min(7,
              Integer(((LOvStart - LBarS) * 8) div (LBarE - LBarS))))
          else
            Result.Timeline[LTimelineLen].StepInBar := 0;
        end
        else
        begin
          Result.Timeline[LTimelineLen].BarIndex := (AChunks[CI].FirstCell + Int64(I)) div 8;
          Result.Timeline[LTimelineLen].StepInBar := Integer((AChunks[CI].FirstCell + Int64(I)) mod 8);
        end;
        Result.Timeline[LTimelineLen].StartFrame := LOvStart;
        Result.Timeline[LTimelineLen].EndFrame := LOvEnd;
        Result.Timeline[LTimelineLen].Origin := AOrigin;
      end;

      for K := 0 to SourceActivityRoleCount - 1 do
      begin
        R := TSourceActivityRole(K);
        LV := 0;
        LPitch := 0;
        if K >= LPartCount then
        begin
          LState := resUnrecorded;
          Inc(Result.Roles[R].UnrecordedCells);
        end
        else
        begin
          LVoice := LCell.Parts[K];
          Inc(Result.Roles[R].TotalFrames, LOvDur);
          if (LVoice.Action = caRest) or (Length(LVoice.Tones) = 0) then
          begin
            LState := resMeasuredRest;
            Inc(Result.Roles[R].RestCells);
            Inc(Result.Roles[R].RestFrames, LOvDur);
          end
          else if LVoice.Action = caAttack then
          begin
            LState := resMeasuredAttack;
            Inc(Result.Roles[R].AttackCells);
            Inc(Result.Roles[R].EmittedAttackCells);
            LAtkLen := Length(Result.Roles[R].AttackStartFrames);
            SetLength(Result.Roles[R].AttackStartFrames, LAtkLen + 1);
            Result.Roles[R].AttackStartFrames[LAtkLen] := LOvStart;
            Inc(Result.Roles[R].ActiveFrames, LOvDur);
            LV := VoiceMeanVelocity(LVoice);
            LPitch := LVoice.Tones[0].Pitch;
            if LV > 0 then
            begin
              LVelSum[R] := LVelSum[R] + ToFloat64(LV);
              Inc(LVelCnt[R]);
            end;
          end
          else
          begin
            LState := resMeasuredHold;
            Inc(Result.Roles[R].HoldCells);
            Inc(Result.Roles[R].EmittedHoldCells);
            Inc(Result.Roles[R].ActiveFrames, LOvDur);
            Inc(Result.Roles[R].HoldFrames, LOvDur);
            LV := VoiceMeanVelocity(LVoice);
            LPitch := LVoice.Tones[0].Pitch;
            if LV > 0 then
            begin
              LVelSum[R] := LVelSum[R] + ToFloat64(LV);
              Inc(LVelCnt[R]);
            end;
          end;
        end;

        if AIncludeTimeline and (LTimelineLen < Length(Result.Timeline)) then
        begin
          Result.Timeline[LTimelineLen].States[R] := LState;
          if K <= 2 then
            Result.Timeline[LTimelineLen].Pitches[K] := LPitch;
          Result.Timeline[LTimelineLen].Velocities[R] := LV;
          if K < Length(LCell.Gates) then
          begin
            Result.Timeline[LTimelineLen].OnsetOffsets[R] := LCell.Gates[K].Timing.DelayFrames;
            Result.Timeline[LTimelineLen].GateFrames[R] := LCell.Gates[K].GateFrames;
          end;
        end;
      end;

      if AIncludeTimeline and (LTimelineLen < Length(Result.Timeline)) then
        Inc(LTimelineLen);
    end;
  end;

  if AIncludeTimeline then
    SetLength(Result.Timeline, LTimelineLen);

  if LCellCount = 0 then
  begin
    AddStageMissingField(Result, SourceActivityStageKey(AStageKind) + '.empty_window');
    Exit;
  end;

  Result.Available := True;
  Result.CellCount := LCellCount;
  { Normalize bar length: for logical journals (fixed 8th cells), 8 cells = 1 bar.
    For performed journals (which split cells into sub-cell steps), use median/mean
    bar duration inferred from total frames if AStageKind = saskPerformedJournal
    only when caller does not supply a grid bar; fallback to 8 logical steps
    estimated from 2.4s (100 BPM) or LTotalMusicFrames / (LCellCount / 8). }
  if (ASharedBarCount > 0) and (ASharedBarFrames > 0.0) then
  begin
    Result.BarCount := ASharedBarCount;
    LBarFrames := ASharedBarFrames;
  end
  else if (AStageKind = saskLogicalJournal) and (LCellCount > 0) then
  begin
    Result.BarCount := Integer(LCellCount div 8);
    LBarFrames := (ToFloat64(LTotalMusicFrames) / ToFloat64(LCellCount)) * 8.0;
  end
  else
  begin
    { For performed journals without a caller bar clock, fall back to 8-cell equivalent }
    Result.BarCount := Integer(LCellCount div 8);
    LBarFrames := 0.0;
  end;

  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    FinalizeRoleActivityCounts(Result.Roles[R], LVelSum[R], LVelCnt[R], LBarFrames);

  Result.Details := Format('chunks=%d cells=%d frames=%d window=%s',
    [Length(AChunks), LCellCount, LTotalMusicFrames, BoolToStr(LUseWindow, True)]);
end;

function AnalyzeStemClipActivity(const AClip: TAudioClip;
  const ARole: TSourceActivityRole; const ACellFrames: Integer;
  const AOrigin: TSourceActivityOrigin; const AWindowStartFrame: Int64;
  const AWindowEndFrame: Int64): TRoleActivityCounts;
var
  LStartF, LEndF, LPos, LCellEnd, F: Int64;
  C, LStep: Integer;
  LSumSq, LTotalSq, LRms, LDb, LPrevDb, LSample: Double;
  LTotalSamples: Int64;
begin
  Result := EmptyRoleActivityCounts(ARole, AOrigin);
  if (AClip.FrameCount <= 0) or (AClip.Channels <= 0) then
  begin
    Result.Origin := saoMissingUnrecorded;
    Exit;
  end;

  LStartF := Max(Int64(0), AWindowStartFrame);
  if (AWindowEndFrame > LStartF) and (AWindowEndFrame <= AClip.FrameCount) then
    LEndF := AWindowEndFrame
  else
    LEndF := AClip.FrameCount;
  if LEndF <= LStartF then Exit;

  LStep := Max(64, ACellFrames);
  LPrevDb := -120.0;
  LTotalSq := 0.0;
  LTotalSamples := 0;

  LPos := LStartF;
  while LPos < LEndF do
  begin
    LCellEnd := Min(LEndF, LPos + Int64(LStep));
    LSumSq := 0.0;
    for F := LPos to LCellEnd - 1 do
      for C := 0 to AClip.Channels - 1 do
      begin
        LSample := AClip.SampleAt(Integer(F), C);
        LSumSq := LSumSq + LSample * LSample;
      end;
    LTotalSq := LTotalSq + LSumSq;
    Inc(LTotalSamples, (LCellEnd - LPos) * Int64(AClip.Channels));

    LRms := Sqrt(LSumSq / Max(1.0, ToFloat64((LCellEnd - LPos) * Int64(AClip.Channels))));
    LDb := 20.0 * Log10(Max(CMinRmsFloor, LRms));

    Inc(Result.TotalFrames, LCellEnd - LPos);
    if LDb < CStemSilenceDb then
    begin
      Inc(Result.RestCells);
      Inc(Result.RestFrames, LCellEnd - LPos);
    end
    else if (LPrevDb < CStemSilenceDb) or ((LDb - LPrevDb) >= CStemAttackJumpDb) then
    begin
      Inc(Result.AttackCells);
      Inc(Result.EmittedAttackCells);
      Inc(Result.ActiveFrames, LCellEnd - LPos);
    end
    else
    begin
      Inc(Result.HoldCells);
      Inc(Result.EmittedHoldCells);
      Inc(Result.ActiveFrames, LCellEnd - LPos);
      Inc(Result.HoldFrames, LCellEnd - LPos);
    end;
    LPrevDb := LDb;
    LPos := LCellEnd;
  end;

  if LTotalSamples > 0 then
    Result.MeanRmsDb := 20.0 * Log10(Max(CMinRmsFloor, Sqrt(LTotalSq / ToFloat64(LTotalSamples))))
  else
    Result.MeanRmsDb := -120.0;

  FinalizeRoleActivityCounts(Result, 0.0, 0, ToFloat64(LStep) * 8.0);
end;

function AnalyzeStemClipsActivity(const AClips: array of TAudioClip;
  const ACellFrames: Integer; const AOrigin: TSourceActivityOrigin;
  const AWindowStartFrame, AWindowEndFrame: Int64): TSourceActivityStage;
var
  K: Integer;
  R: TSourceActivityRole;
  LAny: Boolean;
begin
  Result := EmptySourceActivityStage(saskRenderedStems, AOrigin);
  LAny := False;
  for K := 0 to SourceActivityRoleCount - 1 do
  begin
    R := TSourceActivityRole(K);
    if (K <= High(AClips)) and (AClips[K].FrameCount > 0) then
    begin
      Result.Roles[R] := AnalyzeStemClipActivity(AClips[K], R, ACellFrames, AOrigin,
        AWindowStartFrame, AWindowEndFrame);
      if not LAny then
      begin
        Result.SampleRate := AClips[K].SampleRate;
        Result.StartFrame := Max(Int64(0), AWindowStartFrame);
        if (AWindowEndFrame > Result.StartFrame) and (AWindowEndFrame <= AClips[K].FrameCount) then
          Result.EndFrame := AWindowEndFrame
        else
          Result.EndFrame := AClips[K].FrameCount;
        Result.CellCount := Result.Roles[R].TotalCells;
        Result.BarCount := Integer(Result.CellCount div 8);
        LAny := True;
      end;
    end
    else
      AddStageMissingField(Result, 'stems.' + SourceActivityRoleKey(R));
  end;
  Result.Available := LAny;
  Result.Details := Format('cell_frames=%d frames=%d..%d',
    [Max(64, ACellFrames), Result.StartFrame, Result.EndFrame]);
end;

function HasKnownRoleEvidence(const ACounts: TRoleActivityCounts): Boolean;
begin
  Result := (ACounts.AttackCells + ACounts.HoldCells + ACounts.RestCells +
    ACounts.WeakUncertainCells) > 0;
end;

function BuildSourceActivityReport(const ALabel: String;
  const AStages: array of TSourceActivityStage): TSourceActivityReport;
var
  I, J, LPrevIdx, LLogIdx, LPerfIdx: Integer;
  R: TSourceActivityRole;
  LPrev, LCurr: TRoleActivityCounts;
  LPrevKind, LCurrKind: TSourceActivityStageKind;
  LDivergedCount: Integer;
  LLogAtk, LPerfAtk: Int64;
  LSr: Integer;
  LTol50, LMoveTol, LDelta, LBestDelta: Int64;
  LBestJ, LA, LB: Integer;
  LLogUsed, LPerfUsed: array of Boolean;
  LMatched, LMoved, LSuppressed, LAdded: Int64;
  LLogFrames, LPerfFrames: TSourceActivityInt64Array;
begin
  Result := Default(TSourceActivityReport);
  Result.Valid := True;
  Result.LabelText := ALabel;

  SetLength(Result.Stages, Length(AStages));
  LLogIdx := -1;
  LPerfIdx := -1;
  for I := 0 to High(AStages) do
  begin
    Result.Stages[I] := AStages[I];
    if AStages[I].Available then
    begin
      if AStages[I].Kind = saskLogicalJournal then LLogIdx := I
      else if AStages[I].Kind = saskPerformedJournal then LPerfIdx := I;
    end;
    for J := 0 to High(AStages[I].MissingFields) do
      AddUniqueString(Result.MissingFields, AStages[I].MissingFields[J]);
  end;

  { Cross-stage 4-way suppression attribution + diagnostic-only exact onset
    correspondence (matched within 50 ms, moved within local bar window,
    suppressed planned hits, and added performed hits). }
  if (LLogIdx >= 0) and (LPerfIdx >= 0) then
  begin
    LSr := Result.Stages[LLogIdx].SampleRate;
    if LSr <= 0 then LSr := Result.Stages[LPerfIdx].SampleRate;
    if LSr <= 0 then LSr := 48000;
    LTol50 := Max(Int64(1), Int64(LSr) div 20);
    LMoveTol := Max(LTol50 + 1, (Int64(LSr) * 3) div 4);
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      LLogAtk := Result.Stages[LLogIdx].Roles[R].AttackCells;
      LPerfAtk := Result.Stages[LPerfIdx].Roles[R].AttackCells;
      LLogFrames := Result.Stages[LLogIdx].Roles[R].AttackStartFrames;
      LPerfFrames := Result.Stages[LPerfIdx].Roles[R].AttackStartFrames;
      if (Length(LLogFrames) > 0) or (Length(LPerfFrames) > 0) then
      begin
        SetLength(LLogUsed, Length(LLogFrames));
        for LA := 0 to High(LLogUsed) do LLogUsed[LA] := False;
        SetLength(LPerfUsed, Length(LPerfFrames));
        for LB := 0 to High(LPerfUsed) do LPerfUsed[LB] := False;
        LMatched := 0;
        LMoved := 0;
        LSuppressed := 0;
        LAdded := 0;
        { Pass 1: 1-to-1 nearest match within exact/50ms tolerance }
        for LA := 0 to High(LLogFrames) do
        begin
          LBestJ := -1;
          LBestDelta := LTol50 + 1;
          for LB := 0 to High(LPerfFrames) do
          begin
            if LPerfUsed[LB] then Continue;
            LDelta := Abs(LPerfFrames[LB] - LLogFrames[LA]);
            if (LDelta <= LTol50) and (LDelta < LBestDelta) then
            begin
              LBestDelta := LDelta;
              LBestJ := LB;
            end;
          end;
          if LBestJ >= 0 then
          begin
            LLogUsed[LA] := True;
            LPerfUsed[LBestJ] := True;
            Inc(LMatched);
          end;
        end;
        { Pass 2: 1-to-1 nearest local moved-hit match (>50ms and <=750ms) }
        for LA := 0 to High(LLogFrames) do
        begin
          if LLogUsed[LA] then Continue;
          LBestJ := -1;
          LBestDelta := LMoveTol + 1;
          for LB := 0 to High(LPerfFrames) do
          begin
            if LPerfUsed[LB] then Continue;
            LDelta := Abs(LPerfFrames[LB] - LLogFrames[LA]);
            if (LDelta > LTol50) and (LDelta <= LMoveTol) and (LDelta < LBestDelta) then
            begin
              LBestDelta := LDelta;
              LBestJ := LB;
            end;
          end;
          if LBestJ >= 0 then
          begin
            LLogUsed[LA] := True;
            LPerfUsed[LBestJ] := True;
            Inc(LMoved);
          end;
        end;
        for LA := 0 to High(LLogUsed) do
          if not LLogUsed[LA] then Inc(LSuppressed);
        for LB := 0 to High(LPerfUsed) do
          if not LPerfUsed[LB] then Inc(LAdded);

        Result.Stages[LPerfIdx].Roles[R].HasOnsetCorrespondence := True;
        Result.Stages[LPerfIdx].Roles[R].MatchedOnsetsExactOr50ms := LMatched;
        Result.Stages[LPerfIdx].Roles[R].MovedOnsetHits := LMoved;
        Result.Stages[LPerfIdx].Roles[R].SuppressedPlannedHits := LSuppressed;
        Result.Stages[LPerfIdx].Roles[R].AddedPerformedHits := LAdded;
        if Length(LLogFrames) > 0 then
          Result.Stages[LPerfIdx].Roles[R].PlannedOnsetRetention01 :=
            Max(0.0, Min(1.0, ToFloat64(LMatched) / ToFloat64(Length(LLogFrames))))
        else
          Result.Stages[LPerfIdx].Roles[R].PlannedOnsetRetention01 := 0.0;
      end;

      if LLogAtk > 0 then
      begin
        if LLogAtk > LPerfAtk then
          Result.Stages[LPerfIdx].Roles[R].PerformerSuppressedAttacks := LLogAtk - LPerfAtk
        else
          Result.Stages[LPerfIdx].Roles[R].PerformerSuppressedAttacks := 0;
        Result.Stages[LPerfIdx].Roles[R].PerformerRetentionRatio01 :=
          Max(0.0, Min(1.0, ToFloat64(LPerfAtk) / ToFloat64(LLogAtk)));
        if (Result.Stages[LPerfIdx].Roles[R].PerformerSuppressedAttacks > 0) and
           (Result.Stages[LPerfIdx].Roles[R].PerformerRetentionRatio01 <= 0.40) then
          Result.Stages[LPerfIdx].Roles[R].SuppressionCause := 'performer_suppression';
      end
      else if Result.Stages[LLogIdx].Roles[R].DeliberateSilence then
        Result.Stages[LPerfIdx].Roles[R].SuppressionCause := 'measured_silence'
      else if not HasKnownRoleEvidence(Result.Stages[LLogIdx].Roles[R]) then
        Result.Stages[LPerfIdx].Roles[R].SuppressionCause := 'unknown_evidence';
    end;
  end;
  for I := 0 to High(Result.Stages) do
    if Result.Stages[I].Available and (Result.Stages[I].Kind = saskRenderedStems) then
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
      begin
        if Result.Stages[I].Roles[R].MixerMuted then
          Result.Stages[I].Roles[R].SuppressionCause := 'mixer_muting'
        else if (LPerfIdx >= 0) and (Result.Stages[LPerfIdx].Roles[R].SuppressionCause <> '') then
          Result.Stages[I].Roles[R].SuppressionCause := Result.Stages[LPerfIdx].Roles[R].SuppressionCause
        else if Result.Stages[I].Roles[R].DeliberateSilence then
          Result.Stages[I].Roles[R].SuppressionCause := 'measured_silence';
      end;

  LDivergedCount := 0;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    Result.Divergences[R] := Default(TRoleDivergence);
    Result.Divergences[R].Role := R;
    Result.Divergences[R].DivergenceKind := 'consistent';
    Result.Divergences[R].Summary := 'no cross-stage activity divergence detected';

    LPrevIdx := -1;
    for I := 0 to High(Result.Stages) do
    begin
      if (not Result.Stages[I].Available) or (not HasKnownRoleEvidence(Result.Stages[I].Roles[R])) then
        Continue;

      if LPrevIdx < 0 then
      begin
        LPrevIdx := I;
        Continue;
      end;

      LPrev := Result.Stages[LPrevIdx].Roles[R];
      LCurr := Result.Stages[I].Roles[R];
      LPrevKind := Result.Stages[LPrevIdx].Kind;
      LCurrKind := Result.Stages[I].Kind;

      { 1. Silent or sparse role gained unsupported activity }
      if (LPrev.EmittedActiveRatio01 <= 0.15) and
         (LCurr.EmittedActiveRatio01 >= LPrev.EmittedActiveRatio01 + 0.25) then
      begin
        Result.Divergences[R].Detected := True;
        Result.Divergences[R].FromStage := LPrevKind;
        Result.Divergences[R].ToStage := LCurrKind;
        Result.Divergences[R].DivergenceKind := 'unsupported_activity_added';
        Result.Divergences[R].FromMetric := LPrev.EmittedActiveRatio01;
        Result.Divergences[R].ToMetric := LCurr.EmittedActiveRatio01;
        Result.Divergences[R].Summary := Format(
          '%s -> %s: sparse/silent role gained activity from %.1f%% to %.1f%%',
          [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
           LPrev.EmittedActiveRatio01 * 100.0, LCurr.EmittedActiveRatio01 * 100.0]);
        Inc(LDivergedCount);
        Break;
      end;

      { 2. Substantial measured rests collapsed into continuous activity }
      if (LPrev.RestRatio01 >= 0.25) and
         ((LCurr.RestRatio01 <= 0.08) or ((LPrev.RestRatio01 - LCurr.RestRatio01) >= 0.25)) then
      begin
        Result.Divergences[R].Detected := True;
        Result.Divergences[R].FromStage := LPrevKind;
        Result.Divergences[R].ToStage := LCurrKind;
        Result.Divergences[R].DivergenceKind := 'rest_collapsed_to_activity';
        Result.Divergences[R].FromMetric := LPrev.RestRatio01;
        Result.Divergences[R].ToMetric := LCurr.RestRatio01;
        Result.Divergences[R].Summary := Format(
          '%s -> %s: measured rest ratio collapsed from %.1f%% to %.1f%%',
          [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
           LPrev.RestRatio01 * 100.0, LCurr.RestRatio01 * 100.0]);
        Inc(LDivergedCount);
        Break;
      end;

      { 3. Sustained hold part fragmented into dense re-attacks }
      if (LPrev.HoldRatio01 >= 0.35) and (LPrev.AttackRatePerBar <= 2.5) and
         (LCurr.AttackRatePerBar >= 3.5) and
         (LCurr.AttackRatePerBar >= Max(3.5, LPrev.AttackRatePerBar * 1.8)) then
      begin
        Result.Divergences[R].Detected := True;
        Result.Divergences[R].FromStage := LPrevKind;
        Result.Divergences[R].ToStage := LCurrKind;
        Result.Divergences[R].DivergenceKind := 'sustain_fragmented_to_reattacks';
        Result.Divergences[R].FromMetric := LPrev.AttackRatePerBar;
        Result.Divergences[R].ToMetric := LCurr.AttackRatePerBar;
        Result.Divergences[R].Summary := Format(
          '%s -> %s: sustained part (%.1f%% hold, %.2f atk/bar) fragmented to %.2f atk/bar',
          [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
           LPrev.HoldRatio01 * 100.0, LPrev.AttackRatePerBar, LCurr.AttackRatePerBar]);
        Inc(LDivergedCount);
        Break;
      end;

      { 4. Active role vanished into silence (distinguishing mixer mute, performer suppression & generic drop) }
      if ((LPrev.EmittedActiveRatio01 >= 0.35) and
          (LCurr.EmittedActiveRatio01 <= LPrev.EmittedActiveRatio01 - 0.30)) or
         ((LPrevKind = saskLogicalJournal) and (LCurrKind = saskPerformedJournal) and
          (LPrev.AttackCells >= 4) and (LCurr.PerformerSuppressedAttacks > 0) and
          (LCurr.PerformerRetentionRatio01 >= 0.0) and (LCurr.PerformerRetentionRatio01 <= 0.40)) or
         ((LCurrKind = saskRenderedStems) and LCurr.MixerMuted and (LPrev.AttackCells > 0)) then
      begin
        Result.Divergences[R].Detected := True;
        Result.Divergences[R].FromStage := LPrevKind;
        Result.Divergences[R].ToStage := LCurrKind;
        if (LCurrKind = saskRenderedStems) and LCurr.MixerMuted then
        begin
          Result.Divergences[R].DivergenceKind := 'mixer_muted_silence';
          Result.Divergences[R].FromMetric := LPrev.EmittedActiveRatio01;
          Result.Divergences[R].ToMetric := LCurr.EmittedActiveRatio01;
          Result.Divergences[R].Summary := Format(
            '%s -> %s: stem silenced by mixer mute/zero level (level=%d%%, rms=%.1fdB)',
            [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
             LCurr.MixerLevelPct, LCurr.MeanRmsDb]);
        end
        else if (LPrevKind = saskLogicalJournal) and (LCurrKind = saskPerformedJournal) and
                (LCurr.PerformerSuppressedAttacks > 0) then
        begin
          Result.Divergences[R].DivergenceKind := 'performer_suppressed_attacks';
          Result.Divergences[R].FromMetric := ToFloat64(LPrev.AttackCells);
          Result.Divergences[R].ToMetric := ToFloat64(LCurr.AttackCells);
          Result.Divergences[R].Summary := Format(
            '%s -> %s: performer suppressed %d/%d logical attacks (retention=%.1f%%)',
            [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
             LCurr.PerformerSuppressedAttacks, LPrev.AttackCells,
             LCurr.PerformerRetentionRatio01 * 100.0]);
        end
        else
        begin
          Result.Divergences[R].DivergenceKind := 'activity_dropped_to_silence';
          Result.Divergences[R].FromMetric := LPrev.EmittedActiveRatio01;
          Result.Divergences[R].ToMetric := LCurr.EmittedActiveRatio01;
          Result.Divergences[R].Summary := Format(
            '%s -> %s: active role dropped from %.1f%% to %.1f%%',
            [SourceActivityStageKey(LPrevKind), SourceActivityStageKey(LCurrKind),
             LPrev.EmittedActiveRatio01 * 100.0, LCurr.EmittedActiveRatio01 * 100.0]);
        end;
        Inc(LDivergedCount);
        Break;
      end;

      LPrevIdx := I;
    end;

    if (not Result.Divergences[R].Detected) and (LPrevIdx < 0) then
    begin
      Result.Divergences[R].DivergenceKind := 'unknown_evidence_gap';
      Result.Divergences[R].Summary := 'no stage supplied known evidence for this role';
    end;
  end;

  Result.Summary := Format('%s: %d stages, %d role divergences, %d missing fields',
    [ALabel, Length(Result.Stages), LDivergedCount, Length(Result.MissingFields)]);
end;

function EncodeRoleCountsJSON(const ACounts: TRoleActivityCounts): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('role', SourceActivityRoleKey(ACounts.Role));
  Result.Add('origin', SourceActivityOriginKey(ACounts.Origin));
  Result.Add('total_cells', ACounts.TotalCells);
  Result.Add('measured_attack', ACounts.AttackCells);
  Result.Add('measured_hold', ACounts.HoldCells);
  Result.Add('measured_rest', ACounts.RestCells);
  Result.Add('weak_uncertain', ACounts.WeakUncertainCells);
  Result.Add('unknown_missing', ACounts.UnknownMissingCells);
  Result.Add('unrecorded', ACounts.UnrecordedCells);
  Result.Add('emitted_attack', ACounts.EmittedAttackCells);
  Result.Add('emitted_hold', ACounts.EmittedHoldCells);
  Result.Add('periodic_pitch_cells', ACounts.PeriodicPitchCells);
  Result.Add('spectral_pitch_cells', ACounts.SpectralPitchCells);
  Result.Add('moving_estimate_pitch_cells', ACounts.MovingEstimatePitchCells);
  Result.Add('silent_mix_cells', ACounts.SilentMixCells);
  Result.Add('total_frames', ACounts.TotalFrames);
  Result.Add('active_frames', ACounts.ActiveFrames);
  Result.Add('rest_frames', ACounts.RestFrames);
  Result.Add('hold_frames', ACounts.HoldFrames);
  Result.Add('mean_velocity', Round(ACounts.MeanVelocity * 100.0) / 100.0);
  Result.Add('mean_rms_db', Round(ACounts.MeanRmsDb * 100.0) / 100.0);
  Result.Add('active_ratio', Round(ACounts.ActiveRatio01 * 10000.0) / 10000.0);
  Result.Add('emitted_active_ratio', Round(ACounts.EmittedActiveRatio01 * 10000.0) / 10000.0);
  Result.Add('attack_rate_per_bar', Round(ACounts.AttackRatePerBar * 1000.0) / 1000.0);
  Result.Add('rest_ratio', Round(ACounts.RestRatio01 * 10000.0) / 10000.0);
  Result.Add('hold_ratio', Round(ACounts.HoldRatio01 * 10000.0) / 10000.0);
  Result.Add('weak_ratio', Round(ACounts.WeakRatio01 * 10000.0) / 10000.0);
  Result.Add('deliberate_silence', ACounts.DeliberateSilence);
  if ACounts.PerformerSuppressedAttacks > 0 then
    Result.Add('performer_suppressed_attacks', ACounts.PerformerSuppressedAttacks);
  if ACounts.PerformerRetentionRatio01 >= 0.0 then
    Result.Add('performer_retention_ratio', Round(ACounts.PerformerRetentionRatio01 * 10000.0) / 10000.0);
  if ACounts.HasOnsetCorrespondence then
  begin
    Result.Add('matched_onsets_exact_or_50ms', ACounts.MatchedOnsetsExactOr50ms);
    Result.Add('moved_onset_hits', ACounts.MovedOnsetHits);
    Result.Add('suppressed_planned_hits', ACounts.SuppressedPlannedHits);
    Result.Add('added_performed_hits', ACounts.AddedPerformedHits);
    if ACounts.PlannedOnsetRetention01 >= 0.0 then
      Result.Add('planned_onset_retention', Round(ACounts.PlannedOnsetRetention01 * 10000.0) / 10000.0);
  end;
  if ACounts.MixerMuted then
    Result.Add('mixer_muted', True);
  if ACounts.MixerLevelPct >= 0 then
    Result.Add('mixer_level_pct', ACounts.MixerLevelPct);
  if (ACounts.SuppressionCause <> '') and (ACounts.SuppressionCause <> 'none') then
    Result.Add('suppression_cause', ACounts.SuppressionCause);
  if ACounts.Notes <> '' then
    Result.Add('notes', ACounts.Notes);
end;

function EncodeSourceActivityStageJSON(const AStage: TSourceActivityStage): TJSONObject;
var
  LStageMiss, LTimelineArr, LWinArr: TJSONArray;
  LRolesObj, LCellObj, LStatesObj, LVelsObj, LWinObj: TJSONObject;
  J: Integer;
  R: TSourceActivityRole;
begin
  Result := TJSONObject.Create;
  Result.Add('stage', SourceActivityStageKey(AStage.Kind));
  Result.Add('available', AStage.Available);
  Result.Add('origin', SourceActivityOriginKey(AStage.Origin));
  Result.Add('sample_rate', AStage.SampleRate);
  if AStage.SourceId <> '' then
    Result.Add('source_id', AStage.SourceId);
  Result.Add('start_frame', AStage.StartFrame);
  Result.Add('end_frame', AStage.EndFrame);
  Result.Add('weight', Round(Max(0.0, AStage.Weight) * 10000.0) / 10000.0);
  Result.Add('bar_count', AStage.BarCount);
  Result.Add('cell_count', AStage.CellCount);
  if AStage.Details <> '' then
    Result.Add('details', AStage.Details);

  LStageMiss := TJSONArray.Create;
  for J := 0 to High(AStage.MissingFields) do
    LStageMiss.Add(AStage.MissingFields[J]);
  Result.Add('missing_fields', LStageMiss);

  if Length(AStage.Windows) > 0 then
  begin
    LWinArr := TJSONArray.Create;
    for J := 0 to High(AStage.Windows) do
    begin
      LWinObj := TJSONObject.Create;
      LWinObj.Add('source_id', AStage.Windows[J].SourceId);
      LWinObj.Add('sample_rate', AStage.Windows[J].SampleRate);
      LWinObj.Add('start_frame', AStage.Windows[J].StartFrame);
      LWinObj.Add('end_frame', AStage.Windows[J].EndFrame);
      LWinObj.Add('weight', Round(Max(0.0, AStage.Windows[J].Weight) * 10000.0) / 10000.0);
      LWinObj.Add('bar_count', AStage.Windows[J].BarCount);
      LWinObj.Add('cell_count', AStage.Windows[J].CellCount);
      LWinArr.Add(LWinObj);
    end;
    Result.Add('windows', LWinArr);
  end;

  LRolesObj := TJSONObject.Create;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    LRolesObj.Add(SourceActivityRoleKey(R), EncodeRoleCountsJSON(AStage.Roles[R]));
  Result.Add('roles', LRolesObj);

  if Length(AStage.Timeline) > 0 then
  begin
    LTimelineArr := TJSONArray.Create;
    for J := 0 to High(AStage.Timeline) do
    begin
      LCellObj := TJSONObject.Create;
      LCellObj.Add('cell', AStage.Timeline[J].CellIndex);
      LCellObj.Add('bar', AStage.Timeline[J].BarIndex);
      LCellObj.Add('step', AStage.Timeline[J].StepInBar);
      if AStage.Timeline[J].SourceId <> '' then
        LCellObj.Add('source_id', AStage.Timeline[J].SourceId);
      if AStage.Timeline[J].SampleRate > 0 then
        LCellObj.Add('sample_rate', AStage.Timeline[J].SampleRate);
      if AStage.Timeline[J].Weight > 0.0 then
        LCellObj.Add('weight', Round(AStage.Timeline[J].Weight * 10000.0) / 10000.0);
      LCellObj.Add('start_frame', AStage.Timeline[J].StartFrame);
      LCellObj.Add('end_frame', AStage.Timeline[J].EndFrame);
      LCellObj.Add('origin', SourceActivityOriginKey(AStage.Timeline[J].Origin));
      LCellObj.Add('weak_low_band', AStage.Timeline[J].WeakLowBand);
      LCellObj.Add('backing_break', AStage.Timeline[J].BackingBreak);
      LStatesObj := TJSONObject.Create;
      LVelsObj := TJSONObject.Create;
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
      begin
        LStatesObj.Add(SourceActivityRoleKey(R),
          RoleEvidenceStateKey(AStage.Timeline[J].States[R]));
        LVelsObj.Add(SourceActivityRoleKey(R), AStage.Timeline[J].Velocities[R]);
      end;
      LCellObj.Add('states', LStatesObj);
      LCellObj.Add('velocities', LVelsObj);
      if (AStage.Timeline[J].Pitches[0] > 0) or (AStage.Timeline[J].Pitches[1] > 0) or
         (AStage.Timeline[J].Pitches[2] > 0) then
        LCellObj.Add('pitches', TJSONObject.Create([
          'bass', AStage.Timeline[J].Pitches[0],
          'harmony', AStage.Timeline[J].Pitches[1],
          'lead', AStage.Timeline[J].Pitches[2]]));
      if (AStage.Timeline[J].OnsetOffsets[sarBass] <> 0) or (AStage.Timeline[J].OnsetOffsets[sarHarmony] <> 0) or
         (AStage.Timeline[J].OnsetOffsets[sarLead] <> 0) or (AStage.Timeline[J].OnsetOffsets[sarKick] <> 0) or
         (AStage.Timeline[J].OnsetOffsets[sarSnare] <> 0) or (AStage.Timeline[J].OnsetOffsets[sarHat] <> 0) then
      begin
        LWinObj := TJSONObject.Create;
        for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
          if AStage.Timeline[J].OnsetOffsets[R] <> 0 then
            LWinObj.Add(SourceActivityRoleKey(R), AStage.Timeline[J].OnsetOffsets[R]);
        LCellObj.Add('onset_offsets', LWinObj);
      end;
      if (AStage.Timeline[J].GateFrames[sarBass] <> 0) or (AStage.Timeline[J].GateFrames[sarHarmony] <> 0) or
         (AStage.Timeline[J].GateFrames[sarLead] <> 0) or (AStage.Timeline[J].GateFrames[sarKick] <> 0) or
         (AStage.Timeline[J].GateFrames[sarSnare] <> 0) or (AStage.Timeline[J].GateFrames[sarHat] <> 0) then
      begin
        LWinObj := TJSONObject.Create;
        for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
          if AStage.Timeline[J].GateFrames[R] <> 0 then
            LWinObj.Add(SourceActivityRoleKey(R), AStage.Timeline[J].GateFrames[R]);
        LCellObj.Add('gate_frames', LWinObj);
      end;
      LTimelineArr.Add(LCellObj);
    end;
    Result.Add('timeline', LTimelineArr);
  end;
end;

function ParseStageKindKey(const AKey: String): TSourceActivityStageKind;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  if S = 'proposal' then Result := saskProposal
  else if S = 'pooled_corpus' then Result := saskPooledCorpus
  else if S = 'wfc_domains' then Result := saskWfcDomains
  else if S = 'logical_journal' then Result := saskLogicalJournal
  else if S = 'performed_journal' then Result := saskPerformedJournal
  else if S = 'rendered_stems' then Result := saskRenderedStems
  else Result := saskProposal;
end;

function ParseOriginKey(const AKey: String): TSourceActivityOrigin;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  if S = 'recorded_runtime' then Result := saoRecordedRuntime
  else if S = 'recomputed_from_source' then Result := saoRecomputedFromSource
  else if S = 'synthetic_fixture' then Result := saoSyntheticFixture
  else Result := saoMissingUnrecorded;
end;

function ParseRoleEvidenceStateKey(const AKey: String): TRoleEvidenceState;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  if S = 'measured_attack' then Result := resMeasuredAttack
  else if S = 'measured_hold' then Result := resMeasuredHold
  else if S = 'measured_rest' then Result := resMeasuredRest
  else if S = 'weak_uncertain' then Result := resWeakUncertain
  else if S = 'unknown_missing' then Result := resUnknownMissing
  else Result := resUnrecorded;
end;

function DecodeSourceActivityStageJSON(const AObj: TJSONObject): TSourceActivityStage;
var
  R: TSourceActivityRole;
  LKind: TSourceActivityStageKind;
  LOrig: TSourceActivityOrigin;
  LRolesObj, LRObj, LWinObj, LCellObj, LStObj, LVelObj: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  if AObj = nil then
    Exit(EmptySourceActivityStage(saskProposal, saoMissingUnrecorded));
  LKind := ParseStageKindKey(AObj.Get('stage', 'proposal'));
  LOrig := ParseOriginKey(AObj.Get('origin', 'recorded_runtime'));
  Result := EmptySourceActivityStage(LKind, LOrig);
  Result.Available := AObj.Get('available', False);
  Result.SampleRate := AObj.Get('sample_rate', 0);
  Result.SourceId := AObj.Get('source_id', '');
  Result.StartFrame := AObj.Get('start_frame', Int64(0));
  Result.EndFrame := AObj.Get('end_frame', Int64(0));
  Result.Weight := AObj.Get('weight', 1.0);
  if Result.Weight <= 0.0 then Result.Weight := 1.0;
  Result.BarCount := AObj.Get('bar_count', 0);
  Result.CellCount := AObj.Get('cell_count', Int64(0));
  Result.Details := AObj.Get('details', '');

  if (AObj.Find('missing_fields') <> nil) and (AObj.Find('missing_fields') is TJSONArray) then
  begin
    LArr := AObj.Arrays['missing_fields'];
    for I := 0 to LArr.Count - 1 do
      if LArr[I].JSONType = jtString then
        AddStageMissingField(Result, LArr.Strings[I]);
  end;

  if (AObj.Find('windows') <> nil) and (AObj.Find('windows') is TJSONArray) then
  begin
    LArr := AObj.Arrays['windows'];
    SetLength(Result.Windows, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr[I] is TJSONObject then
      begin
        LWinObj := LArr.Objects[I];
        Result.Windows[I].SourceId := LWinObj.Get('source_id', '');
        Result.Windows[I].SampleRate := LWinObj.Get('sample_rate', 0);
        Result.Windows[I].StartFrame := LWinObj.Get('start_frame', Int64(0));
        Result.Windows[I].EndFrame := LWinObj.Get('end_frame', Int64(0));
        Result.Windows[I].Weight := LWinObj.Get('weight', 1.0);
        Result.Windows[I].BarCount := LWinObj.Get('bar_count', 0);
        Result.Windows[I].CellCount := LWinObj.Get('cell_count', Int64(0));
      end;
  end;

  if (AObj.Find('roles') <> nil) and (AObj.Find('roles') is TJSONObject) then
  begin
    LRolesObj := AObj.Objects['roles'];
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
      if (LRolesObj.Find(SourceActivityRoleKey(R)) <> nil) and
         (LRolesObj.Find(SourceActivityRoleKey(R)) is TJSONObject) then
      begin
        LRObj := LRolesObj.Objects[SourceActivityRoleKey(R)];
        Result.Roles[R].AttackCells := LRObj.Get('measured_attack', Int64(0));
        Result.Roles[R].HoldCells := LRObj.Get('measured_hold', Int64(0));
        Result.Roles[R].RestCells := LRObj.Get('measured_rest', Int64(0));
        Result.Roles[R].WeakUncertainCells := LRObj.Get('weak_uncertain', Int64(0));
        Result.Roles[R].UnknownMissingCells := LRObj.Get('unknown_missing', Int64(0));
        Result.Roles[R].UnrecordedCells := LRObj.Get('unrecorded', Int64(0));
        Result.Roles[R].EmittedAttackCells := LRObj.Get('emitted_attack', Int64(0));
        Result.Roles[R].EmittedHoldCells := LRObj.Get('emitted_hold', Int64(0));
        Result.Roles[R].PeriodicPitchCells := LRObj.Get('periodic_pitch_cells', Int64(0));
        Result.Roles[R].SpectralPitchCells := LRObj.Get('spectral_pitch_cells', Int64(0));
        Result.Roles[R].MovingEstimatePitchCells := LRObj.Get('moving_estimate_pitch_cells', Int64(0));
        Result.Roles[R].SilentMixCells := LRObj.Get('silent_mix_cells', Int64(0));
        Result.Roles[R].TotalFrames := LRObj.Get('total_frames', Int64(0));
        Result.Roles[R].ActiveFrames := LRObj.Get('active_frames', Int64(0));
        Result.Roles[R].RestFrames := LRObj.Get('rest_frames', Int64(0));
        Result.Roles[R].HoldFrames := LRObj.Get('hold_frames', Int64(0));
        Result.Roles[R].MeanVelocity := LRObj.Get('mean_velocity', 0.0);
        Result.Roles[R].MeanRmsDb := LRObj.Get('mean_rms_db', -120.0);
        Result.Roles[R].DeliberateSilence := LRObj.Get('deliberate_silence', False);
        Result.Roles[R].PerformerSuppressedAttacks := LRObj.Get('performer_suppressed_attacks', Int64(0));
        Result.Roles[R].PerformerRetentionRatio01 := LRObj.Get('performer_retention_ratio', -1.0);
        if LRObj.Find('matched_onsets_exact_or_50ms') <> nil then
        begin
          Result.Roles[R].HasOnsetCorrespondence := True;
          Result.Roles[R].MatchedOnsetsExactOr50ms := LRObj.Get('matched_onsets_exact_or_50ms', Int64(0));
          Result.Roles[R].MovedOnsetHits := LRObj.Get('moved_onset_hits', Int64(0));
          Result.Roles[R].SuppressedPlannedHits := LRObj.Get('suppressed_planned_hits', Int64(0));
          Result.Roles[R].AddedPerformedHits := LRObj.Get('added_performed_hits', Int64(0));
          Result.Roles[R].PlannedOnsetRetention01 := LRObj.Get('planned_onset_retention', -1.0);
        end;
        Result.Roles[R].MixerMuted := LRObj.Get('mixer_muted', False);
        Result.Roles[R].MixerLevelPct := LRObj.Get('mixer_level_pct', -1);
        Result.Roles[R].SuppressionCause := LRObj.Get('suppression_cause', '');
        Result.Roles[R].Notes := LRObj.Get('notes', '');
        FinalizeRoleActivityCounts(Result.Roles[R],
          Result.Roles[R].MeanVelocity * ToFloat64(Result.Roles[R].EmittedAttackCells + Result.Roles[R].EmittedHoldCells),
          Result.Roles[R].EmittedAttackCells + Result.Roles[R].EmittedHoldCells, 0.0);
      end;
  end;

  if (AObj.Find('timeline') <> nil) and (AObj.Find('timeline') is TJSONArray) then
  begin
    LArr := AObj.Arrays['timeline'];
    SetLength(Result.Timeline, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr[I] is TJSONObject then
      begin
        LCellObj := LArr.Objects[I];
        Result.Timeline[I] := Default(TRoleCellActivity);
        Result.Timeline[I].CellIndex := LCellObj.Get('cell', Int64(I));
        Result.Timeline[I].BarIndex := LCellObj.Get('bar', Int64(I div 8));
        Result.Timeline[I].StepInBar := LCellObj.Get('step', I mod 8);
        Result.Timeline[I].SourceId := LCellObj.Get('source_id', Result.SourceId);
        Result.Timeline[I].SampleRate := LCellObj.Get('sample_rate', Result.SampleRate);
        Result.Timeline[I].Weight := LCellObj.Get('weight', Result.Weight);
        Result.Timeline[I].StartFrame := LCellObj.Get('start_frame', Int64(0));
        Result.Timeline[I].EndFrame := LCellObj.Get('end_frame', Int64(0));
        Result.Timeline[I].Origin := ParseOriginKey(LCellObj.Get('origin', 'recorded_runtime'));
        Result.Timeline[I].WeakLowBand := LCellObj.Get('weak_low_band', False);
        Result.Timeline[I].BackingBreak := LCellObj.Get('backing_break', False);
        if (LCellObj.Find('states') <> nil) and (LCellObj.Find('states') is TJSONObject) then
        begin
          LStObj := LCellObj.Objects['states'];
          for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
            Result.Timeline[I].States[R] :=
              ParseRoleEvidenceStateKey(LStObj.Get(SourceActivityRoleKey(R), 'unrecorded'));
        end;
        if (LCellObj.Find('velocities') <> nil) and (LCellObj.Find('velocities') is TJSONObject) then
        begin
          LVelObj := LCellObj.Objects['velocities'];
          for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
            Result.Timeline[I].Velocities[R] := LVelObj.Get(SourceActivityRoleKey(R), 0);
        end;
        if (LCellObj.Find('pitches') <> nil) and (LCellObj.Find('pitches') is TJSONObject) then
        begin
          LVelObj := LCellObj.Objects['pitches'];
          Result.Timeline[I].Pitches[0] := LVelObj.Get('bass', 0);
          Result.Timeline[I].Pitches[1] := LVelObj.Get('harmony', 0);
          Result.Timeline[I].Pitches[2] := LVelObj.Get('lead', 0);
        end;
        if (LCellObj.Find('onset_offsets') <> nil) and (LCellObj.Find('onset_offsets') is TJSONObject) then
        begin
          LVelObj := LCellObj.Objects['onset_offsets'];
          for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
            Result.Timeline[I].OnsetOffsets[R] := LVelObj.Get(SourceActivityRoleKey(R), Int64(0));
        end;
        if (LCellObj.Find('gate_frames') <> nil) and (LCellObj.Find('gate_frames') is TJSONObject) then
        begin
          LVelObj := LCellObj.Objects['gate_frames'];
          for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
            Result.Timeline[I].GateFrames[R] := LVelObj.Get(SourceActivityRoleKey(R), Int64(0));
        end;
      end;
  end;
end;

function EncodeSourceActivityReportJSON(const AReport: TSourceActivityReport): TJSONObject;
var
  LStagesArr, LMissArr: TJSONArray;
  LDivsObj, LDivObj: TJSONObject;
  I: Integer;
  R: TSourceActivityRole;
begin
  Result := TJSONObject.Create;
  Result.Add('format', SourceActivityDiagnosticFormat);
  Result.Add('version', SourceActivityDiagnosticVersion);
  Result.Add('valid', AReport.Valid);
  Result.Add('label', AReport.LabelText);
  Result.Add('summary', AReport.Summary);

  LMissArr := TJSONArray.Create;
  for I := 0 to High(AReport.MissingFields) do
    LMissArr.Add(AReport.MissingFields[I]);
  Result.Add('missing_fields', LMissArr);

  LDivsObj := TJSONObject.Create;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LDivObj := TJSONObject.Create;
    LDivObj.Add('detected', AReport.Divergences[R].Detected);
    LDivObj.Add('kind', AReport.Divergences[R].DivergenceKind);
    if AReport.Divergences[R].Detected then
    begin
      LDivObj.Add('from_stage', SourceActivityStageKey(AReport.Divergences[R].FromStage));
      LDivObj.Add('to_stage', SourceActivityStageKey(AReport.Divergences[R].ToStage));
      LDivObj.Add('from_metric', Round(AReport.Divergences[R].FromMetric * 10000.0) / 10000.0);
      LDivObj.Add('to_metric', Round(AReport.Divergences[R].ToMetric * 10000.0) / 10000.0);
    end;
    LDivObj.Add('summary', AReport.Divergences[R].Summary);
    LDivsObj.Add(SourceActivityRoleKey(R), LDivObj);
  end;
  Result.Add('earliest_divergences', LDivsObj);

  LStagesArr := TJSONArray.Create;
  for I := 0 to High(AReport.Stages) do
    LStagesArr.Add(EncodeSourceActivityStageJSON(AReport.Stages[I]));
  Result.Add('stages', LStagesArr);
end;

function FormatSourceActivityReportText(const AReport: TSourceActivityReport): String;
var
  I, J: Integer;
  R: TSourceActivityRole;
  LS: String;
  LC: TRoleActivityCounts;
begin
  LS := '=== Source Activity Diagnostic: ' + AReport.LabelText + ' ===' + LineEnding;
  LS := LS + 'Summary: ' + AReport.Summary + LineEnding;
  if Length(AReport.MissingFields) > 0 then
  begin
    LS := LS + 'Missing fields: ';
    for I := 0 to High(AReport.MissingFields) do
    begin
      if I > 0 then LS := LS + ', ';
      LS := LS + AReport.MissingFields[I];
    end;
    LS := LS + LineEnding;
  end;

  for I := 0 to High(AReport.Stages) do
  begin
    LS := LS + LineEnding + Format('[Stage: %s | available=%s | origin=%s | frames=%d..%d | sr=%d | cells=%d | bars=%d]',
      [SourceActivityStageKey(AReport.Stages[I].Kind),
       BoolToStr(AReport.Stages[I].Available, True),
       SourceActivityOriginKey(AReport.Stages[I].Origin),
       AReport.Stages[I].StartFrame, AReport.Stages[I].EndFrame,
       AReport.Stages[I].SampleRate, AReport.Stages[I].CellCount,
       AReport.Stages[I].BarCount]) + LineEnding;
    if AReport.Stages[I].Details <> '' then
      LS := LS + '  details: ' + AReport.Stages[I].Details + LineEnding;
    if Length(AReport.Stages[I].MissingFields) > 0 then
    begin
      LS := LS + '  missing: ';
      for J := 0 to High(AReport.Stages[I].MissingFields) do
      begin
        if J > 0 then LS := LS + ', ';
        LS := LS + AReport.Stages[I].MissingFields[J];
      end;
      LS := LS + LineEnding;
    end;
    if AReport.Stages[I].Available then
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
      begin
        LC := AReport.Stages[I].Roles[R];
        LS := LS + Format('  %-7s | atk=%4d hold=%4d rest=%4d weak=%4d unk=%4d unrec=%4d | act=%5.1f%% rest=%5.1f%% hold=%5.1f%% atk/bar=%4.2f',
          [SourceActivityRoleKey(R), LC.AttackCells, LC.HoldCells, LC.RestCells,
           LC.WeakUncertainCells, LC.UnknownMissingCells, LC.UnrecordedCells,
           LC.EmittedActiveRatio01 * 100.0, LC.RestRatio01 * 100.0,
           LC.HoldRatio01 * 100.0, LC.AttackRatePerBar]);
        if AReport.Stages[I].Kind = saskRenderedStems then
        begin
          LS := LS + Format(' rms=%.1fdB', [LC.MeanRmsDb]);
          if LC.MixerMuted then
            LS := LS + Format(' mixer_muted(lvl=%d%%)', [LC.MixerLevelPct])
          else if LC.MixerLevelPct >= 0 then
            LS := LS + Format(' lvl=%d%%', [LC.MixerLevelPct]);
        end
        else if (LC.PeriodicPitchCells > 0) or (LC.MovingEstimatePitchCells > 0) or (LC.SpectralPitchCells > 0) then
        begin
          if LC.MovingEstimatePitchCells > 0 then
            LS := LS + Format(' per=%d mov=%d spec=%d', [LC.PeriodicPitchCells, LC.MovingEstimatePitchCells, LC.SpectralPitchCells])
          else
            LS := LS + Format(' per=%d spec=%d', [LC.PeriodicPitchCells, LC.SpectralPitchCells]);
        end;
        if LC.DeliberateSilence then
          LS := LS + ' [deliberate_silence]';
        if LC.PerformerSuppressedAttacks > 0 then
          LS := LS + Format(' [perf_suppressed=%d ret=%.0f%%]', [LC.PerformerSuppressedAttacks, LC.PerformerRetentionRatio01 * 100.0]);
        if LC.HasOnsetCorrespondence then
          LS := LS + Format(' [onsets: match=%d moved=%d supp=%d add=%d exact_ret=%.0f%%]',
            [LC.MatchedOnsetsExactOr50ms, LC.MovedOnsetHits, LC.SuppressedPlannedHits,
             LC.AddedPerformedHits, Max(0.0, LC.PlannedOnsetRetention01) * 100.0]);
        if (LC.SuppressionCause <> '') and (LC.SuppressionCause <> 'none') then
          LS := LS + ' [cause=' + LC.SuppressionCause + ']';
        if LC.Notes <> '' then
          LS := LS + ' (' + LC.Notes + ')';
        LS := LS + LineEnding;
      end;
  end;

  LS := LS + LineEnding + '--- Earliest Per-Role Divergences ---' + LineEnding;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    LS := LS + Format('  %-7s : [%s] %s',
      [SourceActivityRoleKey(R), AReport.Divergences[R].DivergenceKind,
       AReport.Divergences[R].Summary]) + LineEnding;

  Result := LS;
end;

end.
