(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.behavior.negotiate;

{$mode delphi}
{$H+}

{ Stage R2: Composable Purpose-Driven WFC Behavior & Visible Bridge Negotiation.
  Sits strictly in adapters/wfc/ using vendored wfc (TGraph) without modifying
  vendor/wfc/src/.

  Core guarantees:
  1. Immutable snapshot evaluation: EvaluateGraphBehaviors reads only current
     legal domains, active bridges, behavior specs, and replayable plan history.
     No note writes, no peer mutation, no RNG draws, no sub-solver calls.
  2. Legality strictly precedes preference: hard requirements (bkRequirement)
     and active Bridge compatibility rules narrow domains via arc-consistency
     before any soft score tier is ranked.
  3. Ordered score tiers + WFC seeded tie-breaking: candidates are grouped into
     exact Int64 milli-unit score tiers (1000 = 1.0). A strictly stronger
     feasible tier always wins across all seeds; exact ties are resolved via a
     real uniform-weight TGraph solve seeded deterministically.
  4. Reversible backtracking on proven contradiction ONLY: rolling back restores
     domains and recomputes support cleanly (zero ghost support). Reaching
     MaxSearchSteps halts immediately with nsBudgetExhausted (never confused
     with nsProvenContradiction and never silently replaced by a fallback).
  5. Single-observation deduplication across loops, nested combos, and shared
     ancestry via DeduplicateContributions((DecisionId, CandidateKey, EvidenceId)). }

interface

uses
  SysUtils,
  Math,
  wfc,
  pythian.music.relationships,
  pythian.music.behaviors;

type
  TNegotiationStatus = (
    nsSolved,
    nsProvenContradiction,
    nsBudgetExhausted,
    nsInvalidWiring
  );

  TGraphCandidateSpec = record
    CandidateKey: String;
    LocalBaseMilli: Int64;
  end;
  TGraphCandidateSpecs = array of TGraphCandidateSpec;

  TGraphVariableSnapshot = record
    VariableId: String;
    Graph: TMusicalGraphPurpose;
    Port: TMusicalEdgePort;
    RoleName: String;
    Candidates: TGraphCandidateSpecs;
    Pinned: Boolean;
    PinnedCandidateKey: String;
  end;
  TGraphVariableSnapshots = array of TGraphVariableSnapshot;

  TCandidateEvaluation = record
    CandidateKey: String;
    Legal: Boolean;
    LocalBaseMilli: Int64;
    BehaviorDeltaMilli: Int64;
    TotalScoreMilli: Int64;
    Contributions: TSupportContributions;
    ExclusionReasons: TBehaviorStringArray;
  end;
  TCandidateEvaluations = array of TCandidateEvaluation;

  TVariableEvaluation = record
    VariableId: String;
    Graph: TMusicalGraphPurpose;
    Port: TMusicalEdgePort;
    RoleName: String;
    Candidates: TCandidateEvaluations;
    LegalCount: Integer;
  end;
  TVariableEvaluations = array of TVariableEvaluation;

  TVariableDecisionTrace = record
    VariableId: String;
    Graph: TMusicalGraphPurpose;
    Port: TMusicalEdgePort;
    RoleName: String;
    ChosenCandidateKey: String;
    ChosenScoreMilli: Int64;
    WasPinned: Boolean;
    WasTieBreak: Boolean;
    TiedCandidateKeys: TBehaviorStringArray;
    ReconsideredCount: Integer;
    RejectedAlternatives: TBehaviorStringArray;
    RetryReasons: TBehaviorStringArray;
    UsedJointTGraph: Boolean;
    FinalEvaluation: TVariableEvaluation;
  end;
  TVariableDecisionTraces = array of TVariableDecisionTrace;

  TNegotiationOptions = record
    Seed: Cardinal;
    MaxSearchSteps: Integer;
    BidirectionalSoftSupport: Boolean;
  end;

  TNegotiationResult = record
    Status: TNegotiationStatus;
    Detail: String;
    ConflictDetail: String;
    ConflictingVariables: TBehaviorStringArray;
    ConflictingRuleIds: TBehaviorStringArray;
    SearchSteps: Integer;
    BacktrackCount: Integer;
    TGraphDraws: Integer;
    JointTGraphSolves: Integer;
    JointTGraphWitness: TBehaviorStringArray;
    Decisions: TVariableDecisionTraces;
  end;

function DefaultNegotiationOptions(const ASeed: Cardinal = 2026;
  const AMaxSearchSteps: Integer = 512): TNegotiationOptions;

function NegotiationStatusName(const AStatus: TNegotiationStatus): String;

{ Helper builders for tests & live adapters }
function MakeVariableSnapshot(const AVarId: String;
  const AGraph: TMusicalGraphPurpose; const APort: TMusicalEdgePort;
  const ARoleName: String; const ACands: array of TGraphCandidateSpec;
  const APinned: Boolean = False; const APinnedKey: String = ''): TGraphVariableSnapshot;
function MakeCandidateSpec(const AKey: String; const ABaseMilli: Int64): TGraphCandidateSpec;

{ Pure read-only evaluation of current domains + bridges + behaviors.
  Performs zero mutations, zero RNG draws, and zero sub-solver calls. }
function EvaluateGraphBehaviors(
  const AVariables: TGraphVariableSnapshots;
  const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  const ACtx: TBehaviorEvalContext;
  const ABidirectionalSoft: Boolean = True): TVariableEvaluations;

{ Ordered reversible WFC group negotiation over linked purpose graphs. }
function SolveNegotiatedGraphs(
  const AVariables: TGraphVariableSnapshots;
  const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  const ACtx: TBehaviorEvalContext;
  const AOptions: TNegotiationOptions): TNegotiationResult;

{ Convenience lookup on TNegotiationResult }
function FindNegotiatedChoice(const ARes: TNegotiationResult;
  const AVariableId: String; out AChoice: String): Boolean;
function FindNegotiatedTrace(const ARes: TNegotiationResult;
  const AVariableId: String; out ATrace: TVariableDecisionTrace): Boolean;

implementation

type
  TJointTGraphStatus = (
    jtsFeasible,
    jtsProvenContradiction,
    jtsBudgetExhausted,
    jtsSkipped
  );

  TActiveAtom = record
    NodeId: String;
    BridgeId: String;
    TargetGraph: TMusicalGraphPurpose;
    TargetPort: TMusicalEdgePort;
    TargetRoleName: String;
    TargetCandidateKey: String;
    HasWatch: Boolean;
    WatchGraph: TMusicalGraphPurpose;
    WatchPort: TMusicalEdgePort;
    WatchRoleName: String;
    WatchCandidateKey: String;
    EffectiveDeltaMilli: Int64;
    RawDeltaMilli: Int64;
    EvidenceId: String;
    SourceSpan: String;
    Origin: TRelationshipOrigin;
  end;
  TActiveAtoms = array of TActiveAtom;

  TActiveRequirement = record
    NodeId: String;
    BridgeId: String;
    ReqKind: TRequirementKind;
    TargetGraph: TMusicalGraphPurpose;
    TargetPort: TMusicalEdgePort;
    TargetRoleName: String;
    TargetCandidateKey: String;
    HasWatch: Boolean;
    WatchGraph: TMusicalGraphPurpose;
    WatchPort: TMusicalEdgePort;
    WatchRoleName: String;
    WatchCandidateKey: String;
    Reason: String;
    Origin: TRelationshipOrigin;
  end;
  TActiveRequirements = array of TActiveRequirement;

  TBoolMatrix = array of array of Boolean; { [VarIdx][CandIdx] = still legal }
  TIntArray = array of Integer;

function DefaultNegotiationOptions(const ASeed: Cardinal;
  const AMaxSearchSteps: Integer): TNegotiationOptions;
begin
  Result.Seed := ASeed;
  Result.MaxSearchSteps := Max(1, AMaxSearchSteps);
  Result.BidirectionalSoftSupport := True;
end;

function NegotiationStatusName(const AStatus: TNegotiationStatus): String;
begin
  case AStatus of
    nsSolved:              Result := 'solved';
    nsProvenContradiction: Result := 'proven_contradiction';
    nsBudgetExhausted:     Result := 'budget_exhausted';
    nsInvalidWiring:       Result := 'invalid_wiring';
  else
    Result := 'unknown';
  end;
end;

function MakeCandidateSpec(const AKey: String; const ABaseMilli: Int64): TGraphCandidateSpec;
begin
  Result.CandidateKey := AKey;
  Result.LocalBaseMilli := ABaseMilli;
end;

function MakeVariableSnapshot(const AVarId: String;
  const AGraph: TMusicalGraphPurpose; const APort: TMusicalEdgePort;
  const ARoleName: String; const ACands: array of TGraphCandidateSpec;
  const APinned: Boolean; const APinnedKey: String): TGraphVariableSnapshot;
var
  I: Integer;
begin
  Result := Default(TGraphVariableSnapshot);
  Result.VariableId := AVarId;
  Result.Graph := AGraph;
  Result.Port := APort;
  Result.RoleName := ARoleName;
  SetLength(Result.Candidates, Length(ACands));
  for I := 0 to High(ACands) do
    Result.Candidates[I] := ACands[I];
  Result.Pinned := APinned;
  Result.PinnedCandidateKey := APinnedKey;
end;

procedure AppendUniqueStr(var AArr: TBehaviorStringArray; const S: String);
var
  I, N: Integer;
begin
  if S = '' then Exit;
  for I := 0 to High(AArr) do
    if AArr[I] = S then Exit;
  N := Length(AArr);
  SetLength(AArr, N + 1);
  AArr[N] := S;
end;

type
  TBridgeLookupState = (blsUnbound, blsActive, blsMuted, blsOutOfScope, blsMissing);

function LookupBridgeState(const ABridges: TMusicalBridgeSpecs;
  const ABridgeId: String; const ACtx: TBehaviorEvalContext;
  out AIndex: Integer): TBridgeLookupState;
var
  I: Integer;
begin
  AIndex := -1;
  if Trim(ABridgeId) = '' then Exit(blsUnbound);
  for I := 0 to High(ABridges) do
    if ABridges[I].BridgeId = ABridgeId then
    begin
      AIndex := I;
      if not ScopeMatchesContext(ABridges[I].Scope, ACtx) then
        Exit(blsOutOfScope);
      if not ABridges[I].Enabled then
        Exit(blsMuted);
      Exit(blsActive);
    end;
  Result := blsMissing;
end;

function MatchesVarBinding(const AVar: TGraphVariableSnapshot;
  const AGraph: TMusicalGraphPurpose; const APort: TMusicalEdgePort;
  const ARoleName: String): Boolean;
begin
  if AVar.Graph <> AGraph then Exit(False);
  if (AVar.Port <> APort) and not PortsAreCompatible(AVar.Port, APort) then Exit(False);
  if (ARoleName <> '') and (LowerCase(ARoleName) <> LowerCase(AVar.RoleName)) then Exit(False);
  Result := True;
end;

function MatchesKey(const APattern, AKey: String): Boolean;
begin
  Result := (APattern = '*') or (APattern = AKey);
end;

procedure CollectActiveFromSpec(const ASpec: TMusicalBehaviorSpec;
  const ABridges: TMusicalBridgeSpecs; const ACtx: TBehaviorEvalContext;
  var AAtoms: TActiveAtoms; var AReqs: TActiveRequirements);

  procedure Walk(const ANodeIdx: Integer; const AScaleMilli: Int64;
    const AMutedSoft, AMutedReqs: Boolean);
  var
    N: TBehaviorNode;
    I, LCount, LBrIdx: Integer;
    LNewScale: Int64;
    LA: TActiveAtom;
    LR: TActiveRequirement;
    LBrState: TBridgeLookupState;
  begin
    if (ANodeIdx < 0) or (ANodeIdx > High(ASpec.Nodes)) then Exit;
    N := ASpec.Nodes[ANodeIdx];
    case N.Kind of
      bkAtom:
        begin
          if AMutedSoft then Exit;
          LBrState := LookupBridgeState(ABridges, N.BridgeId, ACtx, LBrIdx);
          if not (LBrState in [blsUnbound, blsActive]) then Exit;
          LA := Default(TActiveAtom);
          LA.NodeId := N.NodeId;
          LA.BridgeId := N.BridgeId;
          LA.TargetGraph := N.TargetGraph;
          LA.TargetPort := N.TargetPort;
          LA.TargetRoleName := N.TargetRoleName;
          LA.TargetCandidateKey := N.TargetCandidateKey;
          LA.HasWatch := N.HasWatch;
          LA.WatchGraph := N.WatchGraph;
          LA.WatchPort := N.WatchPort;
          LA.WatchRoleName := N.WatchRoleName;
          LA.WatchCandidateKey := N.WatchCandidateKey;
          LA.RawDeltaMilli := N.DeltaMilli;
          LA.EffectiveDeltaMilli := ScaleMilliValue(N.DeltaMilli, AScaleMilli);
          LA.EvidenceId := N.EvidenceId;
          LA.SourceSpan := N.SourceSpan;
          LA.Origin := N.Origin;
          LCount := Length(AAtoms);
          SetLength(AAtoms, LCount + 1);
          AAtoms[LCount] := LA;
        end;
      bkRequirement:
        begin
          if AMutedReqs then Exit;
          { Keep hard operator requirements distinct from muting a bridge's soft evidence:
            an operator lock/direction survives disabling the bridge's soft influence and
            only yields to explicit requirement mute or its own scope. }
          LBrState := LookupBridgeState(ABridges, N.BridgeId, ACtx, LBrIdx);
          if LBrState = blsOutOfScope then Exit;
          if (LBrState = blsMuted) and not (N.Origin in [roOperatorDirection, roChildDiscovery]) then
            Exit;
          if LBrState = blsMissing then Exit; { caught upstream as nsInvalidWiring }
          LR := Default(TActiveRequirement);
          LR.NodeId := N.NodeId;
          LR.BridgeId := N.BridgeId;
          LR.ReqKind := N.ReqKind;
          LR.TargetGraph := N.TargetGraph;
          LR.TargetPort := N.TargetPort;
          LR.TargetRoleName := N.TargetRoleName;
          LR.TargetCandidateKey := N.TargetCandidateKey;
          LR.HasWatch := N.HasWatch;
          LR.WatchGraph := N.WatchGraph;
          LR.WatchPort := N.WatchPort;
          LR.WatchRoleName := N.WatchRoleName;
          LR.WatchCandidateKey := N.WatchCandidateKey;
          LR.Reason := N.ReqReason;
          LR.Origin := N.Origin;
          LCount := Length(AReqs);
          SetLength(AReqs, LCount + 1);
          AReqs[LCount] := LR;
        end;
      bkCombine:
        for I := 0 to High(N.ChildIndices) do
          Walk(N.ChildIndices[I], AScaleMilli, AMutedSoft, AMutedReqs);
      bkScale:
        begin
          LNewScale := ScaleMilliValue(AScaleMilli, N.ScaleMilli);
          for I := 0 to High(N.ChildIndices) do
            Walk(N.ChildIndices[I], LNewScale, AMutedSoft, AMutedReqs);
        end;
      bkScoped:
        if ScopeMatchesContext(N.Scope, ACtx) then
          for I := 0 to High(N.ChildIndices) do
            Walk(N.ChildIndices[I], AScaleMilli, AMutedSoft, AMutedReqs);
      bkMuted:
        for I := 0 to High(N.ChildIndices) do
          Walk(N.ChildIndices[I], AScaleMilli, True, AMutedReqs or N.MuteRequirements);
      bkWhenHistory:
        if PlanHistoryCount(ACtx.History, N.HistoryKey) >= N.HistoryMinCount then
          for I := 0 to High(N.ChildIndices) do
            Walk(N.ChildIndices[I], AScaleMilli, AMutedSoft, AMutedReqs);
    end;
  end;

begin
  if Length(ASpec.Nodes) = 0 then Exit;
  Walk(ASpec.RootIndex, MilliUnit, False, False);
end;

function BridgePairAllowed(const ABridge: TMusicalBridgeSpec;
  const AFromKey, AToKey: String; out AForbidRuleId: String): Boolean;
var
  I: Integer;
  LHasWhitelist, LMatchedWhitelist: Boolean;
begin
  AForbidRuleId := '';
  if Length(ABridge.CompatibilityRules) = 0 then Exit(True);
  LHasWhitelist := False;
  LMatchedWhitelist := False;
  for I := 0 to High(ABridge.CompatibilityRules) do
  begin
    with ABridge.CompatibilityRules[I] do
    begin
      if Allowed then
      begin
        LHasWhitelist := True;
        if MatchesKey(FromCandidateKey, AFromKey) and MatchesKey(ToCandidateKey, AToKey) then
          LMatchedWhitelist := True;
      end
      else
      begin
        if MatchesKey(FromCandidateKey, AFromKey) and MatchesKey(ToCandidateKey, AToKey) then
        begin
          AForbidRuleId := RuleId;
          Exit(False);
        end;
      end;
    end;
  end;
  if LHasWhitelist and not LMatchedWhitelist then
  begin
    AForbidRuleId := ABridge.BridgeId + ':whitelist';
    Exit(False);
  end;
  Result := True;
end;

function ReqPairAllowed(const AReq: TActiveRequirement;
  const AWatchKey, ATargetKey: String): Boolean;
begin
  case AReq.ReqKind of
    rkForbidPair:
      Result := not (MatchesKey(AReq.WatchCandidateKey, AWatchKey) and
                     MatchesKey(AReq.TargetCandidateKey, ATargetKey));
    rkRequirePair:
      begin
        if MatchesKey(AReq.WatchCandidateKey, AWatchKey) then
          Result := MatchesKey(AReq.TargetCandidateKey, ATargetKey)
        else if MatchesKey(AReq.TargetCandidateKey, ATargetKey) then
          Result := MatchesKey(AReq.WatchCandidateKey, AWatchKey)
        else
          Result := True;
      end;
    rkConditionalRequireCandidate:
      begin
        { Conditional: ONLY when Watch takes WatchCandidateKey must Target take TargetCandidateKey.
          If Watch takes another legal choice, Target remains unconstrained! }
        if MatchesKey(AReq.WatchCandidateKey, AWatchKey) then
          Result := MatchesKey(AReq.TargetCandidateKey, ATargetKey)
        else
          Result := True;
      end;
  else
    Result := True;
  end;
end;

function CopyBoolMatrix(const M: TBoolMatrix): TBoolMatrix;
var
  I, J: Integer;
begin
  Result := nil;
  SetLength(Result, Length(M));
  for I := 0 to High(M) do
  begin
    SetLength(Result[I], Length(M[I]));
    for J := 0 to High(M[I]) do
      Result[I][J] := M[I][J];
  end;
end;

function DomainCount(const M: TBoolMatrix; const AVarIdx: Integer): Integer;
var
  J: Integer;
begin
  Result := 0;
  for J := 0 to High(M[AVarIdx]) do
    if M[AVarIdx][J] then Inc(Result);
end;

function HasLegalKey(const AVar: TGraphVariableSnapshot; const MDom: array of Boolean;
  const APattern: String): Boolean;
var
  J: Integer;
begin
  Result := False;
  for J := 0 to High(AVar.Candidates) do
    if MDom[J] and MatchesKey(APattern, AVar.Candidates[J].CandidateKey) then
      Exit(True);
end;

{ Arc-consistency propagation over pins, unary requirements, binary requirements,
  and active Bridge compatibility rules. Purely legality — NEVER uses soft weights! }
function PropagateLegality(
  const AVariables: TGraphVariableSnapshots;
  const ABridges: TMusicalBridgeSpecs;
  const AReqs: TActiveRequirements;
  const ACtx: TBehaviorEvalContext;
  var ADomains: TBoolMatrix;
  out AConflictDetail: String;
  var AConflictVars, AConflictRules: TBehaviorStringArray): Boolean;
var
  V, C, V2, C2, BI, RI: Integer;
  LChanged, LHasSupport: Boolean;
  LForbidId: String;
begin
  AConflictDetail := '';
  { Step 1: Pins & unary requirements }
  for V := 0 to High(AVariables) do
  begin
    if AVariables[V].Pinned then
    begin
      for C := 0 to High(AVariables[V].Candidates) do
        if AVariables[V].Candidates[C].CandidateKey <> AVariables[V].PinnedCandidateKey then
          ADomains[V][C] := False;
      if DomainCount(ADomains, V) = 0 then
      begin
        AConflictDetail := Format('Pinned value %s is not in domain of %s',
          [AVariables[V].PinnedCandidateKey, AVariables[V].VariableId]);
        AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
        AppendUniqueStr(AConflictRules, 'pin:' + AVariables[V].VariableId);
        Exit(False);
      end;
    end;
  end;

  for RI := 0 to High(AReqs) do
  begin
    if not (AReqs[RI].ReqKind in [rkForbidCandidate, rkRequireCandidate]) then Continue;
    for V := 0 to High(AVariables) do
    begin
      if not MatchesVarBinding(AVariables[V], AReqs[RI].TargetGraph,
               AReqs[RI].TargetPort, AReqs[RI].TargetRoleName) then Continue;
      for C := 0 to High(AVariables[V].Candidates) do
      begin
        if not ADomains[V][C] then Continue;
        if (AReqs[RI].ReqKind = rkForbidCandidate) and
           MatchesKey(AReqs[RI].TargetCandidateKey, AVariables[V].Candidates[C].CandidateKey) then
          ADomains[V][C] := False
        else if (AReqs[RI].ReqKind = rkRequireCandidate) and
                not MatchesKey(AReqs[RI].TargetCandidateKey, AVariables[V].Candidates[C].CandidateKey) then
          ADomains[V][C] := False;
      end;
      if DomainCount(ADomains, V) = 0 then
      begin
        AConflictDetail := Format('Requirement %s (%s) emptied legal domain of %s',
          [AReqs[RI].NodeId, AReqs[RI].Reason, AVariables[V].VariableId]);
        AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
        AppendUniqueStr(AConflictRules, AReqs[RI].NodeId);
        Exit(False);
      end;
    end;
  end;

  { Step 2: Fixed-point AC-3 propagation across all active Bridges & binary Requirements }
  repeat
    LChanged := False;

    { Bridges }
    for BI := 0 to High(ABridges) do
    begin
      if (not ABridges[BI].Enabled) or
         (not ScopeMatchesContext(ABridges[BI].Scope, ACtx)) or
         (Length(ABridges[BI].CompatibilityRules) = 0) then Continue;

      for V := 0 to High(AVariables) do
      begin
        if not MatchesVarBinding(AVariables[V], ABridges[BI].FromGraph,
                 ABridges[BI].FromPort, ABridges[BI].FromRoleName) then Continue;
        for V2 := 0 to High(AVariables) do
        begin
          if V2 = V then Continue;
          if not MatchesVarBinding(AVariables[V2], ABridges[BI].ToGraph,
                   ABridges[BI].ToPort, ABridges[BI].ToRoleName) then Continue;

          { Prune V against V2 }
          for C := 0 to High(AVariables[V].Candidates) do
          begin
            if not ADomains[V][C] then Continue;
            LHasSupport := False;
            for C2 := 0 to High(AVariables[V2].Candidates) do
              if ADomains[V2][C2] and
                 BridgePairAllowed(ABridges[BI], AVariables[V].Candidates[C].CandidateKey,
                   AVariables[V2].Candidates[C2].CandidateKey, LForbidId) then
              begin
                LHasSupport := True;
                Break;
              end;
            if not LHasSupport then
            begin
              ADomains[V][C] := False;
              LChanged := True;
            end;
          end;
          if DomainCount(ADomains, V) = 0 then
          begin
            AConflictDetail := Format('Bridge %s left no compatible choice for %s with %s',
              [ABridges[BI].BridgeId, AVariables[V].VariableId, AVariables[V2].VariableId]);
            AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
            AppendUniqueStr(AConflictVars, AVariables[V2].VariableId);
            AppendUniqueStr(AConflictRules, ABridges[BI].BridgeId);
            Exit(False);
          end;

          { Prune V2 against V }
          for C2 := 0 to High(AVariables[V2].Candidates) do
          begin
            if not ADomains[V2][C2] then Continue;
            LHasSupport := False;
            for C := 0 to High(AVariables[V].Candidates) do
              if ADomains[V][C] and
                 BridgePairAllowed(ABridges[BI], AVariables[V].Candidates[C].CandidateKey,
                   AVariables[V2].Candidates[C2].CandidateKey, LForbidId) then
              begin
                LHasSupport := True;
                Break;
              end;
            if not LHasSupport then
            begin
              ADomains[V2][C2] := False;
              LChanged := True;
            end;
          end;
          if DomainCount(ADomains, V2) = 0 then
          begin
            AConflictDetail := Format('Bridge %s left no compatible choice for %s with %s',
              [ABridges[BI].BridgeId, AVariables[V2].VariableId, AVariables[V].VariableId]);
            AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
            AppendUniqueStr(AConflictVars, AVariables[V2].VariableId);
            AppendUniqueStr(AConflictRules, ABridges[BI].BridgeId);
            Exit(False);
          end;
        end;
      end;
    end;

    { Binary / conditional requirements }
    for RI := 0 to High(AReqs) do
    begin
      if not AReqs[RI].HasWatch then Continue;
      if not (AReqs[RI].ReqKind in [rkForbidPair, rkRequirePair, rkConditionalRequireCandidate]) then Continue;
      for V := 0 to High(AVariables) do
      begin
        if not MatchesVarBinding(AVariables[V], AReqs[RI].WatchGraph,
                 AReqs[RI].WatchPort, AReqs[RI].WatchRoleName) then Continue;
        for V2 := 0 to High(AVariables) do
        begin
          if V2 = V then Continue;
          if not MatchesVarBinding(AVariables[V2], AReqs[RI].TargetGraph,
                   AReqs[RI].TargetPort, AReqs[RI].TargetRoleName) then Continue;

          { Prune Watch V against Target V2 }
          for C := 0 to High(AVariables[V].Candidates) do
          begin
            if not ADomains[V][C] then Continue;
            LHasSupport := False;
            for C2 := 0 to High(AVariables[V2].Candidates) do
              if ADomains[V2][C2] and
                 ReqPairAllowed(AReqs[RI], AVariables[V].Candidates[C].CandidateKey,
                   AVariables[V2].Candidates[C2].CandidateKey) then
              begin
                LHasSupport := True;
                Break;
              end;
            if not LHasSupport then
            begin
              ADomains[V][C] := False;
              LChanged := True;
            end;
          end;
          if DomainCount(ADomains, V) = 0 then
          begin
            AConflictDetail := Format('Requirement %s (%s) left no compatible choice for %s with %s',
              [AReqs[RI].NodeId, AReqs[RI].Reason, AVariables[V].VariableId, AVariables[V2].VariableId]);
            AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
            AppendUniqueStr(AConflictVars, AVariables[V2].VariableId);
            AppendUniqueStr(AConflictRules, AReqs[RI].NodeId);
            Exit(False);
          end;

          { Prune Target V2 against Watch V }
          for C2 := 0 to High(AVariables[V2].Candidates) do
          begin
            if not ADomains[V2][C2] then Continue;
            LHasSupport := False;
            for C := 0 to High(AVariables[V].Candidates) do
              if ADomains[V][C] and
                 ReqPairAllowed(AReqs[RI], AVariables[V].Candidates[C].CandidateKey,
                   AVariables[V2].Candidates[C2].CandidateKey) then
              begin
                LHasSupport := True;
                Break;
              end;
            if not LHasSupport then
            begin
              ADomains[V2][C2] := False;
              LChanged := True;
            end;
          end;
          if DomainCount(ADomains, V2) = 0 then
          begin
            AConflictDetail := Format('Requirement %s (%s) left no compatible choice for %s with %s',
              [AReqs[RI].NodeId, AReqs[RI].Reason, AVariables[V2].VariableId, AVariables[V].VariableId]);
            AppendUniqueStr(AConflictVars, AVariables[V].VariableId);
            AppendUniqueStr(AConflictVars, AVariables[V2].VariableId);
            AppendUniqueStr(AConflictRules, AReqs[RI].NodeId);
            Exit(False);
          end;
        end;
      end;
    end;
  until not LChanged;

  Result := True;
end;

function EvaluateWithDomains(
  const AVariables: TGraphVariableSnapshots;
  const ADomains: TBoolMatrix;
  const AAtoms: TActiveAtoms;
  const ABidirectionalSoft: Boolean): TVariableEvaluations;
var
  V, C, AI, WV, TV, N: Integer;
  LRaw: TSupportContributions;
  LContrib: TSupportContribution;
  LWatchOk, LTargetOk: Boolean;
begin
  Result := nil;
  SetLength(Result, Length(AVariables));
  for V := 0 to High(AVariables) do
  begin
    Result[V] := Default(TVariableEvaluation);
    Result[V].VariableId := AVariables[V].VariableId;
    Result[V].Graph := AVariables[V].Graph;
    Result[V].Port := AVariables[V].Port;
    Result[V].RoleName := AVariables[V].RoleName;
    SetLength(Result[V].Candidates, Length(AVariables[V].Candidates));
    Result[V].LegalCount := 0;

    for C := 0 to High(AVariables[V].Candidates) do
    begin
      Result[V].Candidates[C] := Default(TCandidateEvaluation);
      Result[V].Candidates[C].CandidateKey := AVariables[V].Candidates[C].CandidateKey;
      Result[V].Candidates[C].Legal := ADomains[V][C];
      Result[V].Candidates[C].LocalBaseMilli := AVariables[V].Candidates[C].LocalBaseMilli;
      if not ADomains[V][C] then
      begin
        Result[V].Candidates[C].TotalScoreMilli := Low(Int64) div 4;
        Continue;
      end;
      Inc(Result[V].LegalCount);

      LRaw := nil;
      for AI := 0 to High(AAtoms) do
      begin
        { Forward direction: atom targets variable V }
        if MatchesVarBinding(AVariables[V], AAtoms[AI].TargetGraph,
             AAtoms[AI].TargetPort, AAtoms[AI].TargetRoleName) and
           MatchesKey(AAtoms[AI].TargetCandidateKey, AVariables[V].Candidates[C].CandidateKey) then
        begin
          LWatchOk := not AAtoms[AI].HasWatch;
          if AAtoms[AI].HasWatch then
          begin
            for WV := 0 to High(AVariables) do
              if (WV <> V) and
                 MatchesVarBinding(AVariables[WV], AAtoms[AI].WatchGraph,
                   AAtoms[AI].WatchPort, AAtoms[AI].WatchRoleName) and
                 HasLegalKey(AVariables[WV], ADomains[WV], AAtoms[AI].WatchCandidateKey) then
              begin
                LWatchOk := True;
                Break;
              end;
          end;
          if LWatchOk then
          begin
            LContrib := Default(TSupportContribution);
            LContrib.DecisionId := AVariables[V].VariableId;
            LContrib.CandidateKey := AVariables[V].Candidates[C].CandidateKey;
            LContrib.BehaviorId := AAtoms[AI].NodeId;
            LContrib.BridgeId := AAtoms[AI].BridgeId;
            LContrib.EvidenceId := AAtoms[AI].EvidenceId;
            LContrib.SourceSpan := AAtoms[AI].SourceSpan;
            LContrib.Origin := AAtoms[AI].Origin;
            LContrib.RawDeltaMilli := AAtoms[AI].RawDeltaMilli;
            LContrib.EffectiveDeltaMilli := AAtoms[AI].EffectiveDeltaMilli;
            N := Length(LRaw);
            SetLength(LRaw, N + 1);
            LRaw[N] := LContrib;
          end;
        end;

        { Reverse bi-directional soft affinity: if V is the watched peer and
          the target candidate is legal in the target variable, reflect the
          exact same observation back (deduplicated by EvidenceId!). }
        if ABidirectionalSoft and AAtoms[AI].HasWatch and
           MatchesVarBinding(AVariables[V], AAtoms[AI].WatchGraph,
             AAtoms[AI].WatchPort, AAtoms[AI].WatchRoleName) and
           MatchesKey(AAtoms[AI].WatchCandidateKey, AVariables[V].Candidates[C].CandidateKey) then
        begin
          LTargetOk := False;
          for TV := 0 to High(AVariables) do
            if (TV <> V) and
               MatchesVarBinding(AVariables[TV], AAtoms[AI].TargetGraph,
                 AAtoms[AI].TargetPort, AAtoms[AI].TargetRoleName) and
               HasLegalKey(AVariables[TV], ADomains[TV], AAtoms[AI].TargetCandidateKey) then
            begin
              LTargetOk := True;
              Break;
            end;
          if LTargetOk then
          begin
            LContrib := Default(TSupportContribution);
            LContrib.DecisionId := AVariables[V].VariableId;
            LContrib.CandidateKey := AVariables[V].Candidates[C].CandidateKey;
            LContrib.BehaviorId := AAtoms[AI].NodeId + '@rev';
            LContrib.BridgeId := AAtoms[AI].BridgeId;
            LContrib.EvidenceId := AAtoms[AI].EvidenceId;
            LContrib.SourceSpan := AAtoms[AI].SourceSpan;
            LContrib.Origin := AAtoms[AI].Origin;
            LContrib.RawDeltaMilli := AAtoms[AI].RawDeltaMilli;
            LContrib.EffectiveDeltaMilli := AAtoms[AI].EffectiveDeltaMilli;
            N := Length(LRaw);
            SetLength(LRaw, N + 1);
            LRaw[N] := LContrib;
          end;
        end;
      end;

      Result[V].Candidates[C].Contributions := DeduplicateContributions(LRaw);
      Result[V].Candidates[C].BehaviorDeltaMilli := SumContributionMilli(Result[V].Candidates[C].Contributions);
      Result[V].Candidates[C].TotalScoreMilli :=
        Result[V].Candidates[C].LocalBaseMilli + Result[V].Candidates[C].BehaviorDeltaMilli;
    end;
  end;
end;

function EvaluateGraphBehaviors(
  const AVariables: TGraphVariableSnapshots;
  const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  const ACtx: TBehaviorEvalContext;
  const ABidirectionalSoft: Boolean): TVariableEvaluations;
var
  V, C, I: Integer;
  LDomains: TBoolMatrix;
  LAtoms: TActiveAtoms;
  LReqs: TActiveRequirements;
  LConfDetail: String;
  LConfVars, LConfRules: TBehaviorStringArray;
begin
  SetLength(LDomains, Length(AVariables));
  for V := 0 to High(AVariables) do
  begin
    SetLength(LDomains[V], Length(AVariables[V].Candidates));
    for C := 0 to High(AVariables[V].Candidates) do
      LDomains[V][C] := True;
  end;
  LAtoms := nil;
  LReqs := nil;
  for I := 0 to High(ABehaviors) do
    CollectActiveFromSpec(ABehaviors[I], ABridges, ACtx, LAtoms, LReqs);
  LConfVars := nil;
  LConfRules := nil;
  PropagateLegality(AVariables, ABridges, LReqs, ACtx, LDomains,
    LConfDetail, LConfVars, LConfRules);
  Result := EvaluateWithDomains(AVariables, LDomains, LAtoms, ABidirectionalSoft);
end;

function MixTierSeed(const ABaseSeed: Cardinal; const AVarId: String;
  const ATierRank, AAttempt: Integer): Integer;
var
  H: QWord;
  I: Integer;
begin
  H := QWord(ABaseSeed) xor QWord($9E3779B9);
  for I := 1 to Length(AVarId) do
    H := (((H shl 5) + H) xor QWord(Ord(AVarId[I]))) and QWord($FFFFFFFF);
  H := (H xor (QWord(ATierRank + 1) * QWord(2654435761)) xor
              (QWord(AAttempt + 1) * QWord(2246822519))) and QWord($7FFFFFFF);
  Result := Max(1, Integer(H));
end;

{ Draws one candidate from an equal-score tie tier using a real uniform-weight
  TGraph (vendor/wfc) so seeds vary ONLY exact ties and never beat a higher tier. }
function DrawTieCandidateWithWfcGraph(const ATiedKeys: TBehaviorStringArray;
  const ASeed: Integer; var ATGraphDraws: Integer): String;
var
  G: TGraph;
  R: TGraphSolveReport;
  LAllowed: TGraphValues;
  I: Integer;
begin
  if Length(ATiedKeys) = 0 then Exit('');
  if Length(ATiedKeys) = 1 then Exit(ATiedKeys[0]);
  G := TGraph.Create;
  try
    G.Seed := Max(1, ASeed);
    G.Reshape(1, 1, 1);
    G.SetWrapAxes(False, False, False);
    SetLength(LAllowed, Length(ATiedKeys));
    for I := 0 to High(ATiedKeys) do
    begin
      LAllowed[I] := ATiedKeys[I];
      G.AddValue(ATiedKeys[I], 1);
    end;
    G.SetAllowedValues(0, 0, 0, LAllowed);
    Inc(ATGraphDraws);
    if G.TrySolve(DefaultGraphSolveOptions, R) then
      Result := G.Entry[0, 0, 0].Value
    else
      Result := ATiedKeys[0];
  finally
    G.Free;
  end;
end;

function SolveNegotiatedGraphs(
  const AVariables: TGraphVariableSnapshots;
  const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  const ACtx: TBehaviorEvalContext;
  const AOptions: TNegotiationOptions): TNegotiationResult;
var
  V, C, I: Integer;
  LErr, LOffendingId, LConfDetail: String;
  LDomains: TBoolMatrix;
  LAtoms: TActiveAtoms;
  LReqs: TActiveRequirements;
  LAssigned: array of Boolean;
  LChosenIdx: TIntArray;
  LWasTie: array of Boolean;
  LTiedLists: array of TBehaviorStringArray;
  LReconsider: TIntArray;
  LRejectedAlts: array of TBehaviorStringArray;
  LRetryReasons: array of TBehaviorStringArray;
  LUsedJointTGraph: array of Boolean;
  LDecisionEvals: TVariableEvaluations;
  LOut: TNegotiationResult;

  { Encodes connected variable domains and adjacent bridge/requirement pair rules
    into a real multi-cell TGraph (vendor/wfc) to verify joint connected feasibility,
    retain the connected TGraph witness, and keep backtrack-limit exhaustion distinct
    from proven contradictions. }
  function CheckJointChainFeasibleWithTGraph(const ACurDoms: TBoolMatrix;
    const ASeed: Integer; out ADetail: String;
    out AWitness: TBehaviorStringArray): TJointTGraphStatus;
  var
    G: TGraph;
    R: TGraphSolveReport;
    LGraphOpts: TGraphSolveOptions;
    LV, LC, LC2, BI, RI, NAdj: Integer;
    LTok, LTok2, LForbidId, LPrefix, LRawVal: String;
    LCellVals, LRightVals, LLeftVals: TGraphValues;
    LPairOk: Boolean;
  begin
    ADetail := '';
    AWitness := nil;
    if (Length(AVariables) < 2) or (Length(AVariables) > 32) then Exit(jtsSkipped);
    G := TGraph.Create;
    try
      G.Seed := Max(1, ASeed);
      G.Reshape(Length(AVariables), 1, 1);
      G.SetWrapAxes(False, False, False);
      for LV := 0 to High(AVariables) do
      begin
        LCellVals := nil;
        for LC := 0 to High(AVariables[LV].Candidates) do
          if ACurDoms[LV][LC] then
          begin
            LTok := 'v' + IntToStr(LV) + ':' + AVariables[LV].Candidates[LC].CandidateKey;
            NAdj := Length(LCellVals);
            SetLength(LCellVals, NAdj + 1);
            LCellVals[NAdj] := LTok;
            G.AddValue(LTok, 1);
          end;
        if Length(LCellVals) = 0 then
        begin
          ADetail := 'Empty domain for ' + AVariables[LV].VariableId + ' in joint TGraph';
          Exit(jtsProvenContradiction);
        end;
        G.SetAllowedValues(LV, 0, 0, LCellVals);
      end;

      { Add explicit East/West WFC rules between adjacent variables }
      for LV := 0 to High(AVariables) - 1 do
      begin
        for LC := 0 to High(AVariables[LV].Candidates) do
        begin
          if not ACurDoms[LV][LC] then Continue;
          LTok := 'v' + IntToStr(LV) + ':' + AVariables[LV].Candidates[LC].CandidateKey;
          LRightVals := nil;
          for LC2 := 0 to High(AVariables[LV + 1].Candidates) do
          begin
            if not ACurDoms[LV + 1][LC2] then Continue;
            LPairOk := True;
            for BI := 0 to High(ABridges) do
            begin
              if (not ABridges[BI].Enabled) or
                 (not ScopeMatchesContext(ABridges[BI].Scope, ACtx)) then Continue;
              if MatchesVarBinding(AVariables[LV], ABridges[BI].FromGraph,
                   ABridges[BI].FromPort, ABridges[BI].FromRoleName) and
                 MatchesVarBinding(AVariables[LV + 1], ABridges[BI].ToGraph,
                   ABridges[BI].ToPort, ABridges[BI].ToRoleName) then
              begin
                if not BridgePairAllowed(ABridges[BI],
                     AVariables[LV].Candidates[LC].CandidateKey,
                     AVariables[LV + 1].Candidates[LC2].CandidateKey, LForbidId) then
                begin
                  LPairOk := False;
                  Break;
                end;
              end
              else if MatchesVarBinding(AVariables[LV + 1], ABridges[BI].FromGraph,
                   ABridges[BI].FromPort, ABridges[BI].FromRoleName) and
                 MatchesVarBinding(AVariables[LV], ABridges[BI].ToGraph,
                   ABridges[BI].ToPort, ABridges[BI].ToRoleName) then
              begin
                if not BridgePairAllowed(ABridges[BI],
                     AVariables[LV + 1].Candidates[LC2].CandidateKey,
                     AVariables[LV].Candidates[LC].CandidateKey, LForbidId) then
                begin
                  LPairOk := False;
                  Break;
                end;
              end;
            end;
            if LPairOk then
              for RI := 0 to High(LReqs) do
              begin
                if not LReqs[RI].HasWatch then Continue;
                if not (LReqs[RI].ReqKind in [rkForbidPair, rkRequirePair, rkConditionalRequireCandidate]) then Continue;
                if MatchesVarBinding(AVariables[LV], LReqs[RI].WatchGraph,
                     LReqs[RI].WatchPort, LReqs[RI].WatchRoleName) and
                   MatchesVarBinding(AVariables[LV + 1], LReqs[RI].TargetGraph,
                     LReqs[RI].TargetPort, LReqs[RI].TargetRoleName) then
                begin
                  if not ReqPairAllowed(LReqs[RI],
                       AVariables[LV].Candidates[LC].CandidateKey,
                       AVariables[LV + 1].Candidates[LC2].CandidateKey) then
                  begin
                    LPairOk := False;
                    Break;
                  end;
                end
                else if MatchesVarBinding(AVariables[LV + 1], LReqs[RI].WatchGraph,
                     LReqs[RI].WatchPort, LReqs[RI].WatchRoleName) and
                   MatchesVarBinding(AVariables[LV], LReqs[RI].TargetGraph,
                     LReqs[RI].TargetPort, LReqs[RI].TargetRoleName) then
                begin
                  if not ReqPairAllowed(LReqs[RI],
                       AVariables[LV + 1].Candidates[LC2].CandidateKey,
                       AVariables[LV].Candidates[LC].CandidateKey) then
                  begin
                    LPairOk := False;
                    Break;
                  end;
                end;
              end;
            if LPairOk then
            begin
              NAdj := Length(LRightVals);
              SetLength(LRightVals, NAdj + 1);
              LRightVals[NAdj] := 'v' + IntToStr(LV + 1) + ':' + AVariables[LV + 1].Candidates[LC2].CandidateKey;
            end;
          end;
          if Length(LRightVals) > 0 then
            G.AddValue(LTok, 1).NewRule([gdWest], LRightVals)
          else
            G.AddValue(LTok, 1).DenyAll([gdWest]);
        end;

        for LC2 := 0 to High(AVariables[LV + 1].Candidates) do
        begin
          if not ACurDoms[LV + 1][LC2] then Continue;
          LTok2 := 'v' + IntToStr(LV + 1) + ':' + AVariables[LV + 1].Candidates[LC2].CandidateKey;
          LLeftVals := nil;
          for LC := 0 to High(AVariables[LV].Candidates) do
          begin
            if not ACurDoms[LV][LC] then Continue;
            LPairOk := True;
            for BI := 0 to High(ABridges) do
            begin
              if (not ABridges[BI].Enabled) or
                 (not ScopeMatchesContext(ABridges[BI].Scope, ACtx)) then Continue;
              if MatchesVarBinding(AVariables[LV], ABridges[BI].FromGraph,
                   ABridges[BI].FromPort, ABridges[BI].FromRoleName) and
                 MatchesVarBinding(AVariables[LV + 1], ABridges[BI].ToGraph,
                   ABridges[BI].ToPort, ABridges[BI].ToRoleName) then
              begin
                if not BridgePairAllowed(ABridges[BI],
                     AVariables[LV].Candidates[LC].CandidateKey,
                     AVariables[LV + 1].Candidates[LC2].CandidateKey, LForbidId) then
                begin
                  LPairOk := False;
                  Break;
                end;
              end
              else if MatchesVarBinding(AVariables[LV + 1], ABridges[BI].FromGraph,
                   ABridges[BI].FromPort, ABridges[BI].FromRoleName) and
                 MatchesVarBinding(AVariables[LV], ABridges[BI].ToGraph,
                   ABridges[BI].ToPort, ABridges[BI].ToRoleName) then
              begin
                if not BridgePairAllowed(ABridges[BI],
                     AVariables[LV + 1].Candidates[LC2].CandidateKey,
                     AVariables[LV].Candidates[LC].CandidateKey, LForbidId) then
                begin
                  LPairOk := False;
                  Break;
                end;
              end;
            end;
            if LPairOk then
              for RI := 0 to High(LReqs) do
              begin
                if not LReqs[RI].HasWatch then Continue;
                if not (LReqs[RI].ReqKind in [rkForbidPair, rkRequirePair, rkConditionalRequireCandidate]) then Continue;
                if MatchesVarBinding(AVariables[LV], LReqs[RI].WatchGraph,
                     LReqs[RI].WatchPort, LReqs[RI].WatchRoleName) and
                   MatchesVarBinding(AVariables[LV + 1], LReqs[RI].TargetGraph,
                     LReqs[RI].TargetPort, LReqs[RI].TargetRoleName) then
                begin
                  if not ReqPairAllowed(LReqs[RI],
                       AVariables[LV].Candidates[LC].CandidateKey,
                       AVariables[LV + 1].Candidates[LC2].CandidateKey) then
                  begin
                    LPairOk := False;
                    Break;
                  end;
                end
                else if MatchesVarBinding(AVariables[LV + 1], LReqs[RI].WatchGraph,
                     LReqs[RI].WatchPort, LReqs[RI].WatchRoleName) and
                   MatchesVarBinding(AVariables[LV], LReqs[RI].TargetGraph,
                     LReqs[RI].TargetPort, LReqs[RI].TargetRoleName) then
                begin
                  if not ReqPairAllowed(LReqs[RI],
                       AVariables[LV + 1].Candidates[LC2].CandidateKey,
                       AVariables[LV].Candidates[LC].CandidateKey) then
                  begin
                    LPairOk := False;
                    Break;
                  end;
                end;
              end;
            if LPairOk then
            begin
              NAdj := Length(LLeftVals);
              SetLength(LLeftVals, NAdj + 1);
              LLeftVals[NAdj] := 'v' + IntToStr(LV) + ':' + AVariables[LV].Candidates[LC].CandidateKey;
            end;
          end;
          if Length(LLeftVals) > 0 then
            G.AddValue(LTok2, 1).NewRule([gdEast], LLeftVals)
          else
            G.AddValue(LTok2, 1).DenyAll([gdEast]);
        end;
      end;

      Inc(LOut.JointTGraphSolves);
      LGraphOpts := DefaultGraphSolveOptions;
      LGraphOpts.MaxBacktracks := Max(0, Min(256, AOptions.MaxSearchSteps - LOut.SearchSteps));
      if G.TrySolve(LGraphOpts, R) then
      begin
        SetLength(AWitness, Length(AVariables));
        for LV := 0 to High(AVariables) do
        begin
          LPrefix := 'v' + IntToStr(LV) + ':';
          LRawVal := G.Entry[LV, 0, 0].Value;
          if Copy(LRawVal, 1, Length(LPrefix)) = LPrefix then
            Delete(LRawVal, 1, Length(LPrefix));
          AWitness[LV] := AVariables[LV].VariableId + '=' + LRawVal;
        end;
        Result := jtsFeasible;
      end
      else if R.Status = gssBacktrackLimit then
      begin
        ADetail := Format('Joint WFC TGraph reached backtrack limit (%d) across %d variables',
          [LGraphOpts.MaxBacktracks, Length(AVariables)]);
        Result := jtsBudgetExhausted;
      end
      else
      begin
        ADetail := Format('Joint WFC TGraph proved no connected assignment (%d variables)', [Length(AVariables)]);
        Result := jtsProvenContradiction;
      end;
    finally
      G.Free;
    end;
  end;

  function UnassignedWatchCount(const AVarIdx: Integer): Integer;
  var
    AI, RI, W: Integer;
    LSeen: array of Boolean;
  begin
    Result := 0;
    SetLength(LSeen, Length(AVariables));
    for W := 0 to High(LSeen) do LSeen[W] := False;
    for AI := 0 to High(LAtoms) do
      if LAtoms[AI].HasWatch and
         MatchesVarBinding(AVariables[AVarIdx], LAtoms[AI].TargetGraph,
           LAtoms[AI].TargetPort, LAtoms[AI].TargetRoleName) then
        for W := 0 to High(AVariables) do
          if (W <> AVarIdx) and (not LAssigned[W]) and (not LSeen[W]) and
             MatchesVarBinding(AVariables[W], LAtoms[AI].WatchGraph,
               LAtoms[AI].WatchPort, LAtoms[AI].WatchRoleName) then
          begin
            LSeen[W] := True;
            Inc(Result);
          end;
    for RI := 0 to High(LReqs) do
      if LReqs[RI].HasWatch and
         MatchesVarBinding(AVariables[AVarIdx], LReqs[RI].TargetGraph,
           LReqs[RI].TargetPort, LReqs[RI].TargetRoleName) then
        for W := 0 to High(AVariables) do
          if (W <> AVarIdx) and (not LAssigned[W]) and (not LSeen[W]) and
             MatchesVarBinding(AVariables[W], LReqs[RI].WatchGraph,
               LReqs[RI].WatchPort, LReqs[RI].WatchRoleName) then
          begin
            LSeen[W] := True;
            Inc(Result);
          end;
  end;

  function PickNextVariable(const ADoms: TBoolMatrix;
    const AEvals: TVariableEvaluations): Integer;
  var
    K, C, LCnt, LBestCnt, LWatchCnt, LBestWatch: Integer;
    LTop1, LTop2, LMargin, LBestMargin, LS: Int64;
    LBetter, LForced, LBestForced: Boolean;
  begin
    Result := -1;
    LBestCnt := MaxInt;
    LBestWatch := MaxInt;
    LBestMargin := -1;
    LBestForced := False;
    for K := 0 to High(AVariables) do
    begin
      if LAssigned[K] then Continue;
      LCnt := DomainCount(ADoms, K);
      LForced := LCnt <= 1;
      LWatchCnt := UnassignedWatchCount(K);
      LTop1 := Low(Int64) div 4;
      LTop2 := Low(Int64) div 4;
      if K <= High(AEvals) then
        for C := 0 to High(AEvals[K].Candidates) do
          if ADoms[K][C] then
          begin
            LS := AEvals[K].Candidates[C].TotalScoreMilli;
            if LS > LTop1 then
            begin
              LTop2 := LTop1;
              LTop1 := LS;
            end
            else if LS > LTop2 then
              LTop2 := LS;
          end;
      if LCnt <= 1 then LMargin := 0
      else if LTop2 > (Low(Int64) div 8) then LMargin := LTop1 - LTop2
      else LMargin := 0;

      if Result < 0 then
        LBetter := True
      else if LForced <> LBestForced then
        LBetter := LForced
      else if LWatchCnt <> LBestWatch then
        LBetter := LWatchCnt < LBestWatch
      else if LCnt <> LBestCnt then
        LBetter := LCnt < LBestCnt
      else if LMargin <> LBestMargin then
        LBetter := LMargin > LBestMargin
      else
        LBetter := CompareStr(AVariables[K].VariableId, AVariables[Result].VariableId) < 0;

      if LBetter then
      begin
        LBestForced := LForced;
        LBestWatch := LWatchCnt;
        LBestCnt := LCnt;
        LBestMargin := LMargin;
        Result := K;
      end;
    end;
  end;

  function Search(const ACurDoms: TBoolMatrix): TNegotiationStatus;
  var
    LVarIdx, K, J, LTmp, LTierStart, LTierEnd, LTierRank, LRemainCount, LPickPos, LAttempt: Integer;
    LEvals: TVariableEvaluations;
    LOrder: TIntArray;
    LTierIdx: TIntArray;
    LTierKeys, LAllTierKeys, LWitness: TBehaviorStringArray;
    LPickedKey, LSubConf: String;
    LNextDoms: TBoolMatrix;
    LSubStatus: TNegotiationStatus;
    LTGraphStatus: TJointTGraphStatus;
    LCandIdx: Integer;
    LAnyOpen: Boolean;
  begin
    LAnyOpen := False;
    for K := 0 to High(AVariables) do
      if not LAssigned[K] then begin LAnyOpen := True; Break; end;
    if not LAnyOpen then
      Exit(nsSolved);

    LEvals := EvaluateWithDomains(AVariables, ACurDoms, LAtoms,
      AOptions.BidirectionalSoftSupport);
    LVarIdx := PickNextVariable(ACurDoms, LEvals);
    if LVarIdx < 0 then
      Exit(nsSolved);

    { Collect legal candidate indices and sort strictly descending by TotalScoreMilli,
      canonical tie-break by CandidateKey. }
    LOrder := nil;
    for K := 0 to High(AVariables[LVarIdx].Candidates) do
      if ACurDoms[LVarIdx][K] then
      begin
        J := Length(LOrder);
        SetLength(LOrder, J + 1);
        LOrder[J] := K;
      end;
    if Length(LOrder) = 0 then Exit(nsProvenContradiction);

    for K := 1 to High(LOrder) do
    begin
      LTmp := LOrder[K];
      J := K - 1;
      while (J >= 0) and (
        (LEvals[LVarIdx].Candidates[LOrder[J]].TotalScoreMilli <
         LEvals[LVarIdx].Candidates[LTmp].TotalScoreMilli) or
        ((LEvals[LVarIdx].Candidates[LOrder[J]].TotalScoreMilli =
          LEvals[LVarIdx].Candidates[LTmp].TotalScoreMilli) and
         (CompareStr(AVariables[LVarIdx].Candidates[LOrder[J]].CandidateKey,
                     AVariables[LVarIdx].Candidates[LTmp].CandidateKey) > 0))) do
      begin
        LOrder[J + 1] := LOrder[J];
        Dec(J);
      end;
      LOrder[J + 1] := LTmp;
    end;

    { Walk exact score tiers in strictly descending order }
    LTierStart := 0;
    LTierRank := 0;
    while LTierStart <= High(LOrder) do
    begin
      LTierEnd := LTierStart;
      while (LTierEnd + 1 <= High(LOrder)) and
            (LEvals[LVarIdx].Candidates[LOrder[LTierEnd + 1]].TotalScoreMilli =
             LEvals[LVarIdx].Candidates[LOrder[LTierStart]].TotalScoreMilli) do
        Inc(LTierEnd);

      LRemainCount := LTierEnd - LTierStart + 1;
      SetLength(LTierIdx, LRemainCount);
      SetLength(LAllTierKeys, LRemainCount);
      for K := 0 to LRemainCount - 1 do
      begin
        LTierIdx[K] := LOrder[LTierStart + K];
        LAllTierKeys[K] := AVariables[LVarIdx].Candidates[LTierIdx[K]].CandidateKey;
      end;

      LAttempt := 0;
      while LRemainCount > 0 do
      begin
        if LOut.SearchSteps >= AOptions.MaxSearchSteps then
        begin
          LOut.Detail := Format('Search budget exhausted after %d steps while negotiating %s',
            [LOut.SearchSteps, AVariables[LVarIdx].VariableId]);
          Exit(nsBudgetExhausted);
        end;
        Inc(LOut.SearchSteps);

        SetLength(LTierKeys, LRemainCount);
        for K := 0 to LRemainCount - 1 do
          LTierKeys[K] := AVariables[LVarIdx].Candidates[LTierIdx[K]].CandidateKey;

        if LRemainCount > 1 then
          LPickedKey := DrawTieCandidateWithWfcGraph(LTierKeys,
            MixTierSeed(AOptions.Seed, AVariables[LVarIdx].VariableId, LTierRank, LAttempt),
            LOut.TGraphDraws)
        else
          LPickedKey := LTierKeys[0];

        LPickPos := 0;
        for K := 0 to LRemainCount - 1 do
          if LTierKeys[K] = LPickedKey then begin LPickPos := K; Break; end;
        LCandIdx := LTierIdx[LPickPos];

        { Remove LCandIdx from remaining tier pool in case we backtrack }
        for K := LPickPos to LRemainCount - 2 do
          LTierIdx[K] := LTierIdx[K + 1];
        Dec(LRemainCount);
        Inc(LAttempt);

        { Push reversible frame: narrow LVarIdx to [LCandIdx] and propagate legality }
        LNextDoms := CopyBoolMatrix(ACurDoms);
        for K := 0 to High(LNextDoms[LVarIdx]) do
          LNextDoms[LVarIdx][K] := (K = LCandIdx);

        LWitness := nil;
        LTGraphStatus := jtsSkipped;
        if PropagateLegality(AVariables, ABridges, LReqs, ACtx, LNextDoms,
             LSubConf, LOut.ConflictingVariables, LOut.ConflictingRuleIds) then
          LTGraphStatus := CheckJointChainFeasibleWithTGraph(LNextDoms,
            MixTierSeed(AOptions.Seed, AVariables[LVarIdx].VariableId, LTierRank, LAttempt),
            LSubConf, LWitness)
        else
          LTGraphStatus := jtsProvenContradiction;

        if LTGraphStatus = jtsBudgetExhausted then
        begin
          LOut.Detail := LSubConf;
          Exit(nsBudgetExhausted);
        end
        else if LTGraphStatus in [jtsFeasible, jtsSkipped] then
        begin
          LAssigned[LVarIdx] := True;
          LChosenIdx[LVarIdx] := LCandIdx;
          LWasTie[LVarIdx] := Length(LAllTierKeys) > 1;
          LTiedLists[LVarIdx] := LAllTierKeys;
          LUsedJointTGraph[LVarIdx] := (LTGraphStatus = jtsFeasible);
          LDecisionEvals[LVarIdx] := LEvals[LVarIdx];
          if Length(LWitness) > 0 then
            LOut.JointTGraphWitness := LWitness;

          LSubStatus := Search(LNextDoms);
          if LSubStatus = nsSolved then Exit(nsSolved);
          if LSubStatus = nsBudgetExhausted then Exit(nsBudgetExhausted);

          { Proven contradiction downstream: cleanly pop frame and log exact retry reason }
          LAssigned[LVarIdx] := False;
          LChosenIdx[LVarIdx] := -1;
          AppendUniqueStr(LRejectedAlts[LVarIdx], LPickedKey);
          if LOut.ConflictDetail <> '' then
            LSubConf := LOut.ConflictDetail
          else
            LSubConf := 'downstream contradiction';
          AppendUniqueStr(LRetryReasons[LVarIdx],
            Format('%s=%s failed in combination (%s)',
              [AVariables[LVarIdx].VariableId, LPickedKey, LSubConf]));
          Inc(LOut.BacktrackCount);
          Inc(LReconsider[LVarIdx]);
        end
        else
        begin
          if LOut.ConflictDetail = '' then
            LOut.ConflictDetail := LSubConf;
          AppendUniqueStr(LRejectedAlts[LVarIdx], LPickedKey);
          AppendUniqueStr(LRetryReasons[LVarIdx],
            Format('%s=%s rejected (%s)', [AVariables[LVarIdx].VariableId, LPickedKey, LSubConf]));
          Inc(LOut.BacktrackCount);
          Inc(LReconsider[LVarIdx]);
        end;
      end;

      LTierStart := LTierEnd + 1;
      Inc(LTierRank);
    end;

    Exit(nsProvenContradiction);
  end;

begin
  LOut := Default(TNegotiationResult);

  { Validate all bridges AND behavior bridge bindings before propagation:
    never silently drop an operator lock or soft behavior on a dangling/typo BridgeId! }
  if not ValidateBehaviorBridgeWiring(ABridges, ABehaviors, LErr, LOffendingId) then
  begin
    LOut.Status := nsInvalidWiring;
    LOut.Detail := LErr;
    LOut.ConflictDetail := LErr;
    AppendUniqueStr(LOut.ConflictingRuleIds, LOffendingId);
    Result := LOut;
    Exit;
  end;

  SetLength(LDomains, Length(AVariables));
  SetLength(LAssigned, Length(AVariables));
  SetLength(LChosenIdx, Length(AVariables));
  SetLength(LWasTie, Length(AVariables));
  SetLength(LTiedLists, Length(AVariables));
  SetLength(LReconsider, Length(AVariables));
  SetLength(LRejectedAlts, Length(AVariables));
  SetLength(LRetryReasons, Length(AVariables));
  SetLength(LUsedJointTGraph, Length(AVariables));
  SetLength(LDecisionEvals, Length(AVariables));

  for V := 0 to High(AVariables) do
  begin
    SetLength(LDomains[V], Length(AVariables[V].Candidates));
    for C := 0 to High(AVariables[V].Candidates) do
      LDomains[V][C] := True;
    LAssigned[V] := False;
    LChosenIdx[V] := -1;
    LWasTie[V] := False;
    LTiedLists[V] := nil;
    LReconsider[V] := 0;
    LRejectedAlts[V] := nil;
    LRetryReasons[V] := nil;
    LUsedJointTGraph[V] := False;
  end;

  LAtoms := nil;
  LReqs := nil;
  for I := 0 to High(ABehaviors) do
    CollectActiveFromSpec(ABehaviors[I], ABridges, ACtx, LAtoms, LReqs);

  { Initial legality propagation }
  if not PropagateLegality(AVariables, ABridges, LReqs, ACtx, LDomains,
       LConfDetail, LOut.ConflictingVariables, LOut.ConflictingRuleIds) then
  begin
    LOut.Status := nsProvenContradiction;
    LOut.Detail := LConfDetail;
    LOut.ConflictDetail := LConfDetail;
    Result := LOut;
    Exit;
  end;

  LOut.Status := Search(LDomains);
  if LOut.Status = nsSolved then
  begin
    LOut.Detail := 'solved';
    SetLength(LOut.Decisions, Length(AVariables));
    for V := 0 to High(AVariables) do
    begin
      LOut.Decisions[V] := Default(TVariableDecisionTrace);
      LOut.Decisions[V].VariableId := AVariables[V].VariableId;
      LOut.Decisions[V].Graph := AVariables[V].Graph;
      LOut.Decisions[V].Port := AVariables[V].Port;
      LOut.Decisions[V].RoleName := AVariables[V].RoleName;
      LOut.Decisions[V].WasPinned := AVariables[V].Pinned;
      LOut.Decisions[V].WasTieBreak := LWasTie[V];
      LOut.Decisions[V].TiedCandidateKeys := LTiedLists[V];
      LOut.Decisions[V].ReconsideredCount := LReconsider[V];
      LOut.Decisions[V].RejectedAlternatives := LRejectedAlts[V];
      LOut.Decisions[V].RetryReasons := LRetryReasons[V];
      LOut.Decisions[V].UsedJointTGraph := LUsedJointTGraph[V];
      if (LChosenIdx[V] >= 0) and (LChosenIdx[V] <= High(AVariables[V].Candidates)) then
      begin
        LOut.Decisions[V].ChosenCandidateKey := AVariables[V].Candidates[LChosenIdx[V]].CandidateKey;
        if (V <= High(LDecisionEvals)) and (LChosenIdx[V] <= High(LDecisionEvals[V].Candidates)) then
          LOut.Decisions[V].ChosenScoreMilli := LDecisionEvals[V].Candidates[LChosenIdx[V]].TotalScoreMilli;
      end;
      if V <= High(LDecisionEvals) then
        LOut.Decisions[V].FinalEvaluation := LDecisionEvals[V];
    end;
  end
  else if LOut.Status = nsProvenContradiction then
  begin
    if LOut.Detail = '' then
      LOut.Detail := LOut.ConflictDetail;
    if LOut.Detail = '' then
      LOut.Detail := 'No compatible assignment satisfies all requirements and active bridges';
  end;
  Result := LOut;
end;

function FindNegotiatedChoice(const ARes: TNegotiationResult;
  const AVariableId: String; out AChoice: String): Boolean;
var
  I: Integer;
begin
  AChoice := '';
  for I := 0 to High(ARes.Decisions) do
    if ARes.Decisions[I].VariableId = AVariableId then
    begin
      AChoice := ARes.Decisions[I].ChosenCandidateKey;
      Exit(True);
    end;
  Result := False;
end;

function FindNegotiatedTrace(const ARes: TNegotiationResult;
  const AVariableId: String; out ATrace: TVariableDecisionTrace): Boolean;
var
  I: Integer;
begin
  ATrace := Default(TVariableDecisionTrace);
  for I := 0 to High(ARes.Decisions) do
    if ARes.Decisions[I].VariableId = AVariableId then
    begin
      ATrace := ARes.Decisions[I];
      Exit(True);
    end;
  Result := False;
end;

end.
