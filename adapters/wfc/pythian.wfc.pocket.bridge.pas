(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.pocket.bridge;

{$mode delphi}
{$H+}

{ Stage R3.2: Universal Composable Bass <-> Kit Joint-Pocket Bridge.
  Generalizes Stage R2 composable behaviors and visible bridges to rhythmic
  Bass <-> Kit pocket interplay strictly from measured corpus observations
  (TLearnedDrumPattern, TLearnedTwoBarPocket, GrooveTrans).

  Universal-learner invariants:
  - Zero genre branches, zero named-track rules, zero forced backbeats or
    minimum hit counts.
  - Missing/unknown kit observations contribute 0 votes and never leak onto
    active-drum bars unless explicitly pinned at that bar.
  - Measured silent bars (KitUnknown=False, HitCount=0, SilentSteps>0) receive
    zero hit-injection pressure.
  - Sparse recordings (e.g. sparse Lo-Fi) retain their exact measured sparse
    pocket distribution. }

interface

uses
  SysUtils,
  Math,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.wfc.style.learner,
  pythian.wfc.behavior.negotiate;

type
  TBassKitPocketDecision = record
    BarIndex: Integer;
    Status: TNegotiationStatus;
    ChosenGrooveIndex: Integer;
    ChosenBassMode: String;
    SharedAccentSteps: Integer;
    UsedTransitionSupport: Boolean;
    Stage: String;            { 'pre_evolution' | 'final_runtime' }
    RevisedByPass: String;    { '' | 'evolution_post' }
    RevisionReason: String;
    PriorGrooveIndex: Integer;
    Bridge: TMusicalBridgeSpec;
    KitTrace: TVariableDecisionTrace;
    BassTrace: TVariableDecisionTrace;
  end;
  TBassKitPocketDecisions = array of TBassKitPocketDecision;

{ Negotiates one bar's Bass <-> Kit pocket pairing across a visible Stage R2
  Bridge using strictly measured corpus observations plus optional caller/saved
  composable behaviors. }
function NegotiateBassKitBarPocket(
  const ABarIndex: Integer;
  const APrevGrooveIndex: Integer;
  const ALearned: TLearnedProductionCorpus;
  const ARequireFill: Boolean;
  const AAllowKitUnknown: Boolean;
  const APinnedGrooveIndex: Integer;
  const ASeed: Cardinal;
  const AExtraBehaviors: TMusicalBehaviorSpecList = nil;
  const ASectionName: String = ''): TBassKitPocketDecision;

{ Reconciles a bar's Bass <-> Kit pocket trace after a downstream pass (such as
  WFC multi-graph evolution) finalized or changed the groove choice. Evaluates
  fresh legal alternatives against APrevFinalGrooveIndex so Studio never
  relabels a stale pre-evolution score as the final explanation. }
function ReconcileBassKitBarPocket(
  const ABarIndex: Integer;
  const APrevFinalGrooveIndex: Integer;
  const AFinalGrooveIndex: Integer;
  const APriorGrooveIndex: Integer;
  const ALearned: TLearnedProductionCorpus;
  const ARequireFill: Boolean;
  const AAllowKitUnknown: Boolean;
  const ASeed: Cardinal;
  const ARevisedByPass: String;
  const ARevisionReason: String;
  const AExtraBehaviors: TMusicalBehaviorSpecList = nil;
  const ASectionName: String = ''): TBassKitPocketDecision;

{ Counts exact steps (0..7) where both a measured Bass attack (1..127) and a
  measured Kick or Snare onset (>0) coincide on the same learned bar pattern. }
function CountPatternBassKitSharedAccents(const APat: TLearnedDrumPattern): Integer;

{ Returns normalized Bass <-> Kit mutual alignment ratio [0..1] (Jaccard overlap
  of measured Bass attacks and Kick/Snare accents) so dense chatter patterns
  cannot outscore balanced, tightly aligned pockets purely by raw hit count. }
function MeasurePatternBassKitAlignment01(const APat: TLearnedDrumPattern): Double;

implementation

function CountPatternBassAttacks(const APat: TLearnedDrumPattern): Integer;
var
  S: Integer;
begin
  Result := 0;
  for S := 0 to 7 do
    if (APat.BassSteps[S] >= 1) and (APat.BassSteps[S] <= 127) then
      Inc(Result);
end;

function CountPatternBassKitSharedAccents(const APat: TLearnedDrumPattern): Integer;
var
  S: Integer;
begin
  Result := 0;
  if APat.KitUnknown then Exit(0);
  for S := 0 to 7 do
    if ((APat.BassSteps[S] >= 1) and (APat.BassSteps[S] <= 127)) and
       ((APat.Steps[0, S] > 0) or (APat.Steps[1, S] > 0)) then
      Inc(Result);
end;

function MeasurePatternBassKitAlignment01(const APat: TLearnedDrumPattern): Double;
var
  S, LShared, LUnion: Integer;
  LHasBass, LHasKit: Boolean;
begin
  Result := 0.0;
  if APat.KitUnknown then Exit(0.0);
  LShared := 0;
  LUnion := 0;
  for S := 0 to 7 do
  begin
    LHasBass := (APat.BassSteps[S] >= 1) and (APat.BassSteps[S] <= 127);
    LHasKit := (APat.Steps[0, S] > 0) or (APat.Steps[1, S] > 0);
    if LHasBass or LHasKit then Inc(LUnion);
    if LHasBass and LHasKit then Inc(LShared);
  end;
  if LUnion > 0 then
    Result := LShared / LUnion;
end;

function ClassifyBassPocketMode(const APat: TLearnedDrumPattern): String;
var
  LBassAtks: Integer;
begin
  if (not APat.KitUnknown) and (APat.HitCount = 0) and (APat.SilentSteps <> 0) then
    Exit('measured_silent');
  LBassAtks := CountPatternBassAttacks(APat);
  if LBassAtks >= 4 then
    Result := 'pulsed_attacks'
  else if LBassAtks >= 1 then
    Result := 'sparse_hold'
  else
    Result := 'measured_silent';
end;

function NegotiateBassKitBarPocket(
  const ABarIndex: Integer;
  const APrevGrooveIndex: Integer;
  const ALearned: TLearnedProductionCorpus;
  const ARequireFill: Boolean;
  const AAllowKitUnknown: Boolean;
  const APinnedGrooveIndex: Integer;
  const ASeed: Cardinal;
  const AExtraBehaviors: TMusicalBehaviorSpecList;
  const ASectionName: String): TBassKitPocketDecision;
var
  LPatCount, I, K, LCandCount, LShared: Integer;
  LCands: TGraphCandidateSpecs;
  LCandIndices: array of Integer;
  LBassCands: TGraphCandidateSpecs;
  LBassW: array[0..2] of Double; { 0=pulsed_attacks, 1=sparse_hold, 2=measured_silent }
  LBridge: TMusicalBridgeSpec;
  LBridges: TMusicalBridgeSpecs;
  LVars: TGraphVariableSnapshots;
  LBehs: TMusicalBehaviorSpecList;
  LCtx: TBehaviorEvalContext;
  LRes: TNegotiationResult;
  LMode, LKey, LPinKey, LChoiceKit, LChoiceBass, LSrcSpan: String;
  LTransW: Double;
  LDeltaMilli: Int64;
begin
  Result := Default(TBassKitPocketDecision);
  Result.BarIndex := ABarIndex;
  Result.ChosenGrooveIndex := -1;
  Result.PriorGrooveIndex := -1;
  Result.Stage := 'final_runtime';
  Result.RevisedByPass := '';
  Result.RevisionReason := '';
  Result.Status := nsSolved;
  LPatCount := Min(MaximumLearnedDrumPatterns, Length(ALearned.DrumPatterns));
  if (not ALearned.Valid) or (not ALearned.HasLearnedGroove) or (LPatCount = 0) then Exit;

  { Collect legal candidate groove patterns (never leaking KitUnknown onto active bars
    unless explicitly pinned at this bar or AAllowKitUnknown=True). }
  LCands := nil;
  LCandIndices := nil;
  LCandCount := 0;
  LBassW[0] := 0.0; LBassW[1] := 0.0; LBassW[2] := 0.0;
  for I := 0 to LPatCount - 1 do
  begin
    if (APinnedGrooveIndex >= 0) and (I <> APinnedGrooveIndex) then Continue;
    if (APinnedGrooveIndex < 0) then
    begin
      if ALearned.DrumPatterns[I].KitUnknown and (not AAllowKitUnknown) then Continue;
      if ARequireFill and (not ALearned.DrumPatterns[I].IsFill) then Continue;
      if (not ARequireFill) and ALearned.DrumPatterns[I].IsFill then Continue;
    end;
    SetLength(LCands, LCandCount + 1);
    SetLength(LCandIndices, LCandCount + 1);
    LCands[LCandCount] := MakeCandidateSpec('gp_' + IntToStr(I),
      Max(1000, Round(Max(0.0, ALearned.DrumPatterns[I].Weight) * 4000.0) + 1000));
    LCandIndices[LCandCount] := I;
    Inc(LCandCount);

    LMode := ClassifyBassPocketMode(ALearned.DrumPatterns[I]);
    if LMode = 'pulsed_attacks' then LBassW[0] := LBassW[0] + Max(0.05, ALearned.DrumPatterns[I].Weight)
    else if LMode = 'sparse_hold' then LBassW[1] := LBassW[1] + Max(0.05, ALearned.DrumPatterns[I].Weight)
    else LBassW[2] := LBassW[2] + Max(0.05, ALearned.DrumPatterns[I].Weight);
  end;

  { If fill filter yielded 0 candidates, fall back to all non-KitUnknown patterns cleanly }
  if LCandCount = 0 then
    for I := 0 to LPatCount - 1 do
    begin
      if ALearned.DrumPatterns[I].KitUnknown and (not AAllowKitUnknown) and (APinnedGrooveIndex <> I) then Continue;
      SetLength(LCands, LCandCount + 1);
      SetLength(LCandIndices, LCandCount + 1);
      LCands[LCandCount] := MakeCandidateSpec('gp_' + IntToStr(I),
        Max(1000, Round(Max(0.0, ALearned.DrumPatterns[I].Weight) * 4000.0) + 1000));
      LCandIndices[LCandCount] := I;
      Inc(LCandCount);
      LMode := ClassifyBassPocketMode(ALearned.DrumPatterns[I]);
      if LMode = 'pulsed_attacks' then LBassW[0] := LBassW[0] + Max(0.05, ALearned.DrumPatterns[I].Weight)
      else if LMode = 'sparse_hold' then LBassW[1] := LBassW[1] + Max(0.05, ALearned.DrumPatterns[I].Weight)
      else LBassW[2] := LBassW[2] + Max(0.05, ALearned.DrumPatterns[I].Weight);
    end;
  if LCandCount = 0 then Exit;

  LBassCands := nil;
  if LBassW[0] > 0.0 then
  begin
    SetLength(LBassCands, Length(LBassCands) + 1);
    LBassCands[High(LBassCands)] := MakeCandidateSpec('pulsed_attacks', 1000 + Round(LBassW[0] * 3000.0));
  end;
  if LBassW[1] > 0.0 then
  begin
    SetLength(LBassCands, Length(LBassCands) + 1);
    LBassCands[High(LBassCands)] := MakeCandidateSpec('sparse_hold', 1000 + Round(LBassW[1] * 3000.0));
  end;
  if (LBassW[2] > 0.0) or (Length(LBassCands) = 0) then
  begin
    SetLength(LBassCands, Length(LBassCands) + 1);
    LBassCands[High(LBassCands)] := MakeCandidateSpec('measured_silent', 1000 + Round(LBassW[2] * 3000.0));
  end;

  LBridge := MakeBridgeSpec(
    Format('br_bass_kit_b%d', [ABarIndex]),
    Format('Bass Pocket <-> Kit Groove (Bar %d)', [ABarIndex]),
    mgpBass, mepPickupOptions, 'bass',
    mgpPercussion, mepEntryOptions, 'kit',
    roMeasuredSource, True);
  SetLength(LBridges, 1);
  LBridges[0] := LBridge;

  if APinnedGrooveIndex >= 0 then LPinKey := 'gp_' + IntToStr(APinnedGrooveIndex)
  else LPinKey := '';

  SetLength(LVars, 2);
  LVars[0] := MakeVariableSnapshot(
    Format('bass_pocket_b%d', [ABarIndex]), mgpBass, mepPickupOptions, 'bass', LBassCands);
  LVars[1] := MakeVariableSnapshot(
    Format('kit_groove_b%d', [ABarIndex]), mgpPercussion, mepEntryOptions, 'kit', LCands,
    APinnedGrooveIndex >= 0, LPinKey);

  LBehs := nil;
  for K := 0 to LCandCount - 1 do
  begin
    I := LCandIndices[K];
    LKey := 'gp_' + IntToStr(I);
    LMode := ClassifyBassPocketMode(ALearned.DrumPatterns[I]);
    LSrcSpan := Format('%d..%d', [ALearned.DrumPatterns[I].Example.FirstFrame,
                                  ALearned.DrumPatterns[I].Example.EndFrame]);

    { 1. Measured two-bar pocket transition from previous bar (0 votes when unobserved!) }
    if ALearned.HasGrooveTrans and (APrevGrooveIndex >= 0) and (APrevGrooveIndex < LPatCount) then
    begin
      LTransW := ALearned.GrooveTrans[APrevGrooveIndex, I];
      if LTransW > 1e-6 then
      begin
        LDeltaMilli := Max(100, Round(LTransW * 3000.0));
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := BehaviorAtom(
          Format('pocket_trans_b%d_gp%d', [ABarIndex, I]),
          Format('Measured two-bar pocket transition %d->%d (%.2f)', [APrevGrooveIndex, I, LTransW]),
          mgpPercussion, mepEntryOptions, 'kit', LKey,
          LDeltaMilli, Format('obs_trans:%d->%d', [APrevGrooveIndex, I]),
          roMeasuredSource, LSrcSpan, LBridge.BridgeId);
      end;
    end;

    { 2. Measured Bass <-> Kit joint-pocket coupling: uses normalized mutual
         alignment ratio (Jaccard overlap) rather than raw attack count so
         balanced pockets aren't drowned out by dense chatter bars (0 on unknown/silent). }
    LShared := CountPatternBassKitSharedAccents(ALearned.DrumPatterns[I]);
    if (not ALearned.DrumPatterns[I].KitUnknown) and (LShared > 0) then
    begin
      LDeltaMilli := Max(150, Min(1100,
        Round(MeasurePatternBassKitAlignment01(ALearned.DrumPatterns[I]) * 1100.0)));
      SetLength(LBehs, Length(LBehs) + 1);
      LBehs[High(LBehs)] := BehaviorAtom(
        Format('bass_kit_cohesion_b%d_gp%d', [ABarIndex, I]),
        Format('Measured %d shared Bass+Kit accent(s) (align=%.2f) in %s',
          [LShared, MeasurePatternBassKitAlignment01(ALearned.DrumPatterns[I]), LMode]),
        mgpPercussion, mepEntryOptions, 'kit', LKey,
        LDeltaMilli, Format('obs_bk_cohesion:%d:%s', [I, LSrcSpan]),
        roMeasuredSource, LSrcSpan, LBridge.BridgeId,
        True, mgpBass, mepPickupOptions, 'bass', LMode);
    end;
  end;

  for K := 0 to High(AExtraBehaviors) do
  begin
    SetLength(LBehs, Length(LBehs) + 1);
    LBehs[High(LBehs)] := AExtraBehaviors[K];
  end;

  LCtx := Default(TBehaviorEvalContext);
  LCtx.BarIndex := ABarIndex;
  LCtx.PhraseIndex := ABarIndex div 2;
  LCtx.SectionName := ASectionName;

  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx,
    DefaultNegotiationOptions(ASeed xor Cardinal((ABarIndex + 1) * 104729), 128));

  Result.Status := LRes.Status;
  Result.Bridge := LBridge;
  if LRes.Status = nsSolved then
  begin
    FindNegotiatedChoice(LRes, LVars[1].VariableId, LChoiceKit);
    FindNegotiatedChoice(LRes, LVars[0].VariableId, LChoiceBass);
    FindNegotiatedTrace(LRes, LVars[1].VariableId, Result.KitTrace);
    FindNegotiatedTrace(LRes, LVars[0].VariableId, Result.BassTrace);
    Result.ChosenBassMode := LChoiceBass;
    if Copy(LChoiceKit, 1, 3) = 'gp_' then
      Result.ChosenGrooveIndex := StrToIntDef(Copy(LChoiceKit, 4, 8), -1);
    if (Result.ChosenGrooveIndex >= 0) and (Result.ChosenGrooveIndex < LPatCount) then
    begin
      Result.SharedAccentSteps := CountPatternBassKitSharedAccents(ALearned.DrumPatterns[Result.ChosenGrooveIndex]);
      if ALearned.HasGrooveTrans and (APrevGrooveIndex >= 0) and (APrevGrooveIndex < LPatCount) then
        Result.UsedTransitionSupport := ALearned.GrooveTrans[APrevGrooveIndex, Result.ChosenGrooveIndex] > 1e-6;
    end;
  end;
end;

function ReconcileBassKitBarPocket(
  const ABarIndex: Integer;
  const APrevFinalGrooveIndex: Integer;
  const AFinalGrooveIndex: Integer;
  const APriorGrooveIndex: Integer;
  const ALearned: TLearnedProductionCorpus;
  const ARequireFill: Boolean;
  const AAllowKitUnknown: Boolean;
  const ASeed: Cardinal;
  const ARevisedByPass: String;
  const ARevisionReason: String;
  const AExtraBehaviors: TMusicalBehaviorSpecList;
  const ASectionName: String): TBassKitPocketDecision;
var
  LPatCount, I, LFoundIdx, N: Integer;
  LFinalKey: String;
  LCand: TCandidateEvaluation;
  LCntb: TSupportContribution;
begin
  { 1. Evaluate legal alternatives in the ACTUAL post-evolution previous-bar
       context (unpinned so alternatives reflect true post-evolution options). }
  Result := NegotiateBassKitBarPocket(ABarIndex, APrevFinalGrooveIndex, ALearned,
    ARequireFill, AAllowKitUnknown, -1, ASeed, AExtraBehaviors, ASectionName);
  Result.Stage := 'final_runtime';
  Result.RevisedByPass := Trim(ARevisedByPass);
  Result.RevisionReason := Trim(ARevisionReason);
  Result.PriorGrooveIndex := APriorGrooveIndex;

  LPatCount := Min(MaximumLearnedDrumPatterns, Length(ALearned.DrumPatterns));
  if (AFinalGrooveIndex < 0) or (AFinalGrooveIndex >= LPatCount) then
    Exit;

  LFinalKey := 'gp_' + IntToStr(AFinalGrooveIndex);
  Result.ChosenGrooveIndex := AFinalGrooveIndex;
  Result.ChosenBassMode := ClassifyBassPocketMode(ALearned.DrumPatterns[AFinalGrooveIndex]);
  Result.SharedAccentSteps := CountPatternBassKitSharedAccents(ALearned.DrumPatterns[AFinalGrooveIndex]);
  Result.UsedTransitionSupport := ALearned.HasGrooveTrans and
    (APrevFinalGrooveIndex >= 0) and (APrevFinalGrooveIndex < LPatCount) and
    (ALearned.GrooveTrans[APrevFinalGrooveIndex, AFinalGrooveIndex] > 1e-6);
  Result.KitTrace.ChosenCandidateKey := LFinalKey;
  Result.BassTrace.ChosenCandidateKey := Result.ChosenBassMode;

  LFoundIdx := -1;
  for I := 0 to High(Result.KitTrace.FinalEvaluation.Candidates) do
    if Result.KitTrace.FinalEvaluation.Candidates[I].CandidateKey = LFinalKey then
    begin
      LFoundIdx := I;
      Break;
    end;
  if LFoundIdx < 0 then
  begin
    LCand := Default(TCandidateEvaluation);
    LCand.CandidateKey := LFinalKey;
    LCand.LocalBaseMilli := Max(1000, Round(Max(0.0, ALearned.DrumPatterns[AFinalGrooveIndex].Weight) * 4000.0) + 1000);
    LCand.TotalScoreMilli := LCand.LocalBaseMilli;
    LCand.Legal := True;
    N := Length(Result.KitTrace.FinalEvaluation.Candidates);
    SetLength(Result.KitTrace.FinalEvaluation.Candidates, N + 1);
    Result.KitTrace.FinalEvaluation.Candidates[N] := LCand;
    LFoundIdx := N;
  end;

  if Result.RevisedByPass <> '' then
  begin
    LCntb := Default(TSupportContribution);
    LCntb.BehaviorId := Format('%s_bar_%d', [Result.RevisedByPass, ABarIndex]);
    LCntb.EvidenceId := Format('revised_gp:%d->%d', [APriorGrooveIndex, AFinalGrooveIndex]);
    LCntb.Origin := roMeasuredSource;
    LCntb.EffectiveDeltaMilli := 0;
    N := Length(Result.KitTrace.FinalEvaluation.Candidates[LFoundIdx].Contributions);
    SetLength(Result.KitTrace.FinalEvaluation.Candidates[LFoundIdx].Contributions, N + 1);
    Result.KitTrace.FinalEvaluation.Candidates[LFoundIdx].Contributions[N] := LCntb;
  end;
end;

end.
