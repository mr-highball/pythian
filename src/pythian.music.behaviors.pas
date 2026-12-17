(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.behaviors;

{$mode delphi}
{$H+}

{ Portable composable musical behavior & visible graph-bridge contracts
  (native Free Pascal + pas2js).
  Strictly independent of WFC, browser APIs, audio devices, and filesystems.

  Design invariants:
  - Every graph has one clear musical purpose (Phrase, Bass, Percussion,
    Arrangement, LeadSynth, Harmony) and declares typed offer/consume ports.
  - Cross-graph links are first-class visible Bridges (TMusicalBridgeSpec)
    connecting FromGraph.FromPort <-> ToGraph.ToPort with explicit pair
    compatibility rules and attached composable behaviors.
  - Support arithmetic uses exact Int64 milli-units (1000 = 1.0) so native
    and browser evaluations agree bit-for-bit across all platforms.
  - Requirements (hard legality rules) are structurally distinct from soft
    support deltas; scaling or muting soft preferences never weakens a lock.
  - Single-observation deduplication by (DecisionId, CandidateKey, EvidenceId)
    guarantees one recording observation is counted once across nested combos,
    shared ancestry, and two-graph loops while distinct observations still add.
  - Versioned pure-text codec (EncodeBehaviorBundleText / DecodeBehaviorBundleText)
    serializes data-driven behavior trees and visible bridges with zero code
    execution and identical round-trip across native and pas2js. }

interface

uses
  SysUtils,
  pythian.music.relationships;

const
  MusicalBehaviorFormatVersion = 1;
  MilliUnit = 1000;

type
  TMusicalGraphPurpose = (
    mgpPhrase,
    mgpBass,
    mgpPercussion,
    mgpArrangement,
    mgpLeadSynth,
    mgpHarmony
  );

  TMusicalEdgePort = (
    mepEndingOptions,
    mepSpaceInput,
    mepPhraseInput,
    mepPickupOptions,
    mepAccentInput,
    mepArcOptions,
    mepReturnWindow,
    mepEntryOptions
  );

  TBehaviorKind = (
    bkAtom,
    bkRequirement,
    bkCombine,
    bkScale,
    bkScoped,
    bkMuted,
    bkWhenHistory
  );

  TRequirementKind = (
    rkForbidCandidate,
    rkRequireCandidate,
    rkForbidPair,
    rkRequirePair,
    rkConditionalRequireCandidate
  );

  TBehaviorScope = record
    HasSection: Boolean;
    SectionName: String;
    HasBarRange: Boolean;
    StartBar: Integer;
    EndBar: Integer;
    HasPhraseIndex: Boolean;
    PhraseIndex: Integer;
    HasRelationId: Boolean;
    RelationId: String;
    HasRoleName: Boolean;
    RoleName: String;
  end;

  { Explicit legality pair rule owned by a visible Bridge. }
  TBridgePairRule = record
    RuleId: String;
    FromCandidateKey: String;
    ToCandidateKey: String;
    Allowed: Boolean; { True = whitelist compatibility when any whitelist exists; False = explicit forbid }
    Reason: String;
    Origin: TRelationshipOrigin;
  end;
  TBridgePairRules = array of TBridgePairRule;

  { First-class visible Bridge connecting two musical purpose graphs. }
  TMusicalBridgeSpec = record
    Version: Integer;
    BridgeId: String;
    LabelText: String;
    FromGraph: TMusicalGraphPurpose;
    FromPort: TMusicalEdgePort;
    FromRoleName: String;
    ToGraph: TMusicalGraphPurpose;
    ToPort: TMusicalEdgePort;
    ToRoleName: String;
    Enabled: Boolean;
    Origin: TRelationshipOrigin;
    Scope: TBehaviorScope;
    CompatibilityRules: TBridgePairRules;
  end;
  TMusicalBridgeSpecs = array of TMusicalBridgeSpec;

  TBehaviorStringArray = array of String;

  TBehaviorNode = record
    NodeId: String;
    Kind: TBehaviorKind;
    LabelText: String;
    Origin: TRelationshipOrigin;
    { Shared binding targets (used by bkAtom & bkRequirement) }
    BridgeId: String;
    TargetGraph: TMusicalGraphPurpose;
    TargetPort: TMusicalEdgePort;
    TargetRoleName: String;
    TargetCandidateKey: String;
    { Optional peer watch (used by cross-graph atoms & pair/conditional rules) }
    HasWatch: Boolean;
    WatchGraph: TMusicalGraphPurpose;
    WatchPort: TMusicalEdgePort;
    WatchRoleName: String;
    WatchCandidateKey: String;
    { Soft support delta in milli-units (bkAtom): 1000 = +1.0 }
    DeltaMilli: Int64;
    { Canonical underlying observation ID for single-observation deduplication }
    EvidenceId: String;
    SourceSpan: String;
    { Hard requirement payload (bkRequirement) }
    ReqKind: TRequirementKind;
    ReqReason: String;
    { Combinator payloads }
    ScaleMilli: Int64;          { bkScale: 1000 = 1.0x, 2000 = 2.0x }
    Scope: TBehaviorScope;      { bkScoped }
    MuteRequirements: Boolean;  { bkMuted: default False preserves hard locks }
    HistoryKey: String;         { bkWhenHistory }
    HistoryMinCount: Integer;   { bkWhenHistory }
    { Indices of children inside owning TMusicalBehaviorSpec.Nodes }
    ChildIndices: array of Integer;
  end;
  TBehaviorNodes = array of TBehaviorNode;

  { Value-semantic composable behavior specification (zero raw pointers,
    zero leaks under -gh, identical in native FPC and pas2js).
    RootIndex points to the root node inside Nodes. }
  TMusicalBehaviorSpec = record
    Version: Integer;
    RootIndex: Integer;
    Nodes: TBehaviorNodes;
  end;
  TMusicalBehaviorSpecList = array of TMusicalBehaviorSpec;

  { Replayable musical plan history visible to bkWhenHistory behaviors. }
  TBehaviorHistoryEntry = record
    Key: String;
    Count: Integer;
    LastBar: Integer;
  end;
  TBehaviorPlanHistory = array of TBehaviorHistoryEntry;

  { Read-only evaluation context for one decision coordinate. }
  TBehaviorEvalContext = record
    SectionName: String;
    BarIndex: Integer;
    PhraseIndex: Integer;
    RelationId: String;
    RoleName: String;
    History: TBehaviorPlanHistory;
  end;

  { Auditable single contribution from one behavior atom to one candidate. }
  TSupportContribution = record
    DecisionId: String;
    CandidateKey: String;
    BehaviorId: String;
    BridgeId: String;
    EvidenceId: String;
    SourceSpan: String;
    Origin: TRelationshipOrigin;
    RawDeltaMilli: Int64;
    EffectiveDeltaMilli: Int64;
    WasDeduplicated: Boolean;
    DeduplicatedFromIds: TBehaviorStringArray;
  end;
  TSupportContributions = array of TSupportContribution;

  { Bundle of bridges + behaviors serialized together across save/reopen/reblend. }
  TMusicalBehaviorBundle = record
    Version: Integer;
    BundleId: String;
    Bridges: TMusicalBridgeSpecs;
    Behaviors: TMusicalBehaviorSpecList;
  end;

{ Enum name / parser helpers }
function GraphPurposeName(const AG: TMusicalGraphPurpose): String;
function TryParseGraphPurpose(const AName: String; out AG: TMusicalGraphPurpose): Boolean;
function EdgePortName(const AP: TMusicalEdgePort): String;
function TryParseEdgePort(const AName: String; out AP: TMusicalEdgePort): Boolean;
function BehaviorKindName(const AK: TBehaviorKind): String;
function TryParseBehaviorKind(const AName: String; out AK: TBehaviorKind): Boolean;
function RequirementKindName(const AK: TRequirementKind): String;
function TryParseRequirementKind(const AName: String; out AK: TRequirementKind): Boolean;
function TryParseRelationshipOrigin(const AName: String; out AO: TRelationshipOrigin): Boolean;

{ Port & bridge validation }
function PortsAreCompatible(const AOffer, AConsume: TMusicalEdgePort): Boolean;
function ValidateBridgeSpec(const ABridge: TMusicalBridgeSpec; out AError: String): Boolean;
function ValidateBehaviorBridgeWiring(const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  out AError, AOffendingId: String): Boolean;

{ Scope & history helpers }
function ScopeAll: TBehaviorScope;
function ScopeSection(const ASectionName: String): TBehaviorScope;
function ScopeBars(const AStartBar, AEndBar: Integer): TBehaviorScope;
function ScopePhrase(const APhraseIndex: Integer): TBehaviorScope;
function ScopeMatchesContext(const AScope: TBehaviorScope; const ACtx: TBehaviorEvalContext): Boolean;
procedure RecordPlanHistory(var AHistory: TBehaviorPlanHistory; const AKey: String;
  const ABarIndex: Integer; const ADelta: Integer = 1);
function PlanHistoryCount(const AHistory: TBehaviorPlanHistory; const AKey: String): Integer;

{ Visible Bridge builder helpers }
function MakeBridgeSpec(const ABridgeId, ALabel: String;
  const AFromGraph: TMusicalGraphPurpose; const AFromPort: TMusicalEdgePort; const AFromRole: String;
  const AToGraph: TMusicalGraphPurpose; const AToPort: TMusicalEdgePort; const AToRole: String;
  const AOrigin: TRelationshipOrigin = roLearnedCorpus;
  const AEnabled: Boolean = True): TMusicalBridgeSpec;
procedure AddBridgePairRule(var ABridge: TMusicalBridgeSpec;
  const ARuleId, AFromKey, AToKey: String; const AAllowed: Boolean;
  const AReason: String; const AOrigin: TRelationshipOrigin = roOperatorDirection);

{ Pure composable behavior constructors }
function BehaviorAtom(const AId, ALabel: String;
  const ATargetGraph: TMusicalGraphPurpose; const ATargetPort: TMusicalEdgePort;
  const ATargetRole, ATargetCandidateKey: String;
  const ADeltaMilli: Int64; const AEvidenceId: String;
  const AOrigin: TRelationshipOrigin = roMeasuredSource;
  const ASourceSpan: String = '';
  const ABridgeId: String = '';
  const AHasWatch: Boolean = False;
  const AWatchGraph: TMusicalGraphPurpose = mgpPhrase;
  const AWatchPort: TMusicalEdgePort = mepEndingOptions;
  const AWatchRole: String = '';
  const AWatchCandidateKey: String = ''): TMusicalBehaviorSpec;

function BehaviorRequirement(const AId, ALabel: String;
  const AReqKind: TRequirementKind;
  const ATargetGraph: TMusicalGraphPurpose; const ATargetPort: TMusicalEdgePort;
  const ATargetRole, ATargetCandidateKey: String;
  const AReason: String;
  const AOrigin: TRelationshipOrigin = roOperatorDirection;
  const ABridgeId: String = '';
  const AHasWatch: Boolean = False;
  const AWatchGraph: TMusicalGraphPurpose = mgpPhrase;
  const AWatchPort: TMusicalEdgePort = mepEndingOptions;
  const AWatchRole: String = '';
  const AWatchCandidateKey: String = ''): TMusicalBehaviorSpec;

function BehaviorCombine(const AId, ALabel: String;
  const AChildren: array of TMusicalBehaviorSpec): TMusicalBehaviorSpec;
function BehaviorWithStrength(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AScaleMilli: Int64): TMusicalBehaviorSpec;
function BehaviorDuring(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AScope: TBehaviorScope): TMusicalBehaviorSpec;
function BehaviorMuted(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AMuteRequirements: Boolean = False): TMusicalBehaviorSpec;
function BehaviorWhenHistory(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AHistoryKey: String;
  const AMinCount: Integer = 1): TMusicalBehaviorSpec;

{ Rebind all atoms/requirements targeting AFromGraph/AFromPort to a new graph/port/role
  (e.g. rebinding a percussion entrance behavior to mgpLeadSynth).
  Validates port compatibility against any watched peer port; sets AError on mismatch. }
function RebindBehaviorTarget(const ASpec: TMusicalBehaviorSpec;
  const AOldGraph, ANewGraph: TMusicalGraphPurpose;
  const ANewPort: TMusicalEdgePort; const ANewRoleName: String;
  out AError: String): TMusicalBehaviorSpec;

{ Exact integer milli-unit scaling: (ADeltaMilli * AScaleMilli) div 1000, rounding toward zero. }
function ScaleMilliValue(const ADeltaMilli, AScaleMilli: Int64): Int64;

{ Canonical sorting and single-observation deduplication by
  (DecisionId, CandidateKey, EvidenceId). }
procedure CanonicalSortContributions(var AContribs: TSupportContributions);
function DeduplicateContributions(const AContribs: TSupportContributions): TSupportContributions;
function SumContributionMilli(const AContribs: TSupportContributions): Int64;

{ Portable deterministic text serialization (native + pas2js). }
function EncodeBehaviorBundleText(const ABundle: TMusicalBehaviorBundle): String;
function DecodeBehaviorBundleText(const AText: String;
  out ABundle: TMusicalBehaviorBundle; out AError: String): Boolean;

implementation

const
  CGraphPurposeNames: array[TMusicalGraphPurpose] of String = (
    'phrase', 'bass', 'percussion', 'arrangement', 'lead_synth', 'harmony'
  );
  CEdgePortNames: array[TMusicalEdgePort] of String = (
    'ending_options', 'space_input', 'phrase_input', 'pickup_options',
    'accent_input', 'arc_options', 'return_window', 'entry_options'
  );
  CBehaviorKindNames: array[TBehaviorKind] of String = (
    'atom', 'requirement', 'combine', 'scale', 'scoped', 'muted', 'when_history'
  );
  CReqKindNames: array[TRequirementKind] of String = (
    'forbid_candidate', 'require_candidate', 'forbid_pair', 'require_pair',
    'conditional_require_candidate'
  );

function GraphPurposeName(const AG: TMusicalGraphPurpose): String;
begin
  Result := CGraphPurposeNames[AG];
end;

function TryParseGraphPurpose(const AName: String; out AG: TMusicalGraphPurpose): Boolean;
var
  K: TMusicalGraphPurpose;
  L: String;
begin
  L := LowerCase(Trim(AName));
  for K := Low(TMusicalGraphPurpose) to High(TMusicalGraphPurpose) do
    if CGraphPurposeNames[K] = L then
    begin
      AG := K;
      Exit(True);
    end;
  AG := mgpPhrase;
  Result := False;
end;

function EdgePortName(const AP: TMusicalEdgePort): String;
begin
  Result := CEdgePortNames[AP];
end;

function TryParseEdgePort(const AName: String; out AP: TMusicalEdgePort): Boolean;
var
  K: TMusicalEdgePort;
  L: String;
begin
  L := LowerCase(Trim(AName));
  for K := Low(TMusicalEdgePort) to High(TMusicalEdgePort) do
    if CEdgePortNames[K] = L then
    begin
      AP := K;
      Exit(True);
    end;
  AP := mepEndingOptions;
  Result := False;
end;

function BehaviorKindName(const AK: TBehaviorKind): String;
begin
  Result := CBehaviorKindNames[AK];
end;

function TryParseBehaviorKind(const AName: String; out AK: TBehaviorKind): Boolean;
var
  K: TBehaviorKind;
  L: String;
begin
  L := LowerCase(Trim(AName));
  for K := Low(TBehaviorKind) to High(TBehaviorKind) do
    if CBehaviorKindNames[K] = L then
    begin
      AK := K;
      Exit(True);
    end;
  AK := bkAtom;
  Result := False;
end;

function RequirementKindName(const AK: TRequirementKind): String;
begin
  Result := CReqKindNames[AK];
end;

function TryParseRequirementKind(const AName: String; out AK: TRequirementKind): Boolean;
var
  K: TRequirementKind;
  L: String;
begin
  L := LowerCase(Trim(AName));
  for K := Low(TRequirementKind) to High(TRequirementKind) do
    if CReqKindNames[K] = L then
    begin
      AK := K;
      Exit(True);
    end;
  AK := rkForbidCandidate;
  Result := False;
end;

function TryParseRelationshipOrigin(const AName: String; out AO: TRelationshipOrigin): Boolean;
var
  K: TRelationshipOrigin;
  L: String;
begin
  L := LowerCase(Trim(AName));
  for K := Low(TRelationshipOrigin) to High(TRelationshipOrigin) do
    if RelationshipOriginName(K) = L then
    begin
      AO := K;
      Exit(True);
    end;
  AO := roMeasuredSource;
  Result := False;
end;

function PortsAreCompatible(const AOffer, AConsume: TMusicalEdgePort): Boolean;
begin
  if AOffer = AConsume then Exit(True);
  case AOffer of
    mepEndingOptions:
      Result := AConsume in [mepSpaceInput, mepPhraseInput, mepReturnWindow, mepEntryOptions, mepArcOptions, mepPickupOptions];
    mepSpaceInput:
      Result := AConsume in [mepEndingOptions, mepEntryOptions, mepReturnWindow, mepPickupOptions];
    mepPhraseInput:
      Result := AConsume in [mepEndingOptions, mepArcOptions, mepReturnWindow, mepEntryOptions];
    mepPickupOptions:
      Result := AConsume in [mepAccentInput, mepEntryOptions, mepSpaceInput, mepEndingOptions];
    mepAccentInput:
      Result := AConsume in [mepPickupOptions, mepEntryOptions, mepArcOptions];
    mepArcOptions:
      Result := AConsume in [mepReturnWindow, mepPhraseInput, mepEndingOptions, mepEntryOptions, mepAccentInput];
    mepReturnWindow:
      Result := AConsume in [mepArcOptions, mepEndingOptions, mepPhraseInput, mepSpaceInput, mepEntryOptions];
    mepEntryOptions:
      Result := AConsume in [mepSpaceInput, mepAccentInput, mepEndingOptions, mepPickupOptions, mepPhraseInput, mepArcOptions, mepReturnWindow];
  else
    Result := False;
  end;
end;

function ValidateBridgeSpec(const ABridge: TMusicalBridgeSpec; out AError: String): Boolean;
begin
  AError := '';
  if Trim(ABridge.BridgeId) = '' then
  begin
    AError := 'BridgeId must not be empty';
    Exit(False);
  end;
  if not PortsAreCompatible(ABridge.FromPort, ABridge.ToPort) then
  begin
    AError := Format('Incompatible bridge ports: %s.%s cannot connect to %s.%s',
      [GraphPurposeName(ABridge.FromGraph), EdgePortName(ABridge.FromPort),
       GraphPurposeName(ABridge.ToGraph), EdgePortName(ABridge.ToPort)]);
    Exit(False);
  end;
  Result := True;
end;

function ValidateBehaviorBridgeWiring(const ABridges: TMusicalBridgeSpecs;
  const ABehaviors: TMusicalBehaviorSpecList;
  out AError, AOffendingId: String): Boolean;

  function MatchesBridgeEndpoint(const ABridge: TMusicalBridgeSpec;
    const AGraph: TMusicalGraphPurpose; const APort: TMusicalEdgePort;
    const ARole: String; const AUseFrom: Boolean): Boolean;
  var
    LG: TMusicalGraphPurpose;
    LP: TMusicalEdgePort;
    LR: String;
  begin
    if AUseFrom then
    begin
      LG := ABridge.FromGraph;
      LP := ABridge.FromPort;
      LR := ABridge.FromRoleName;
    end
    else
    begin
      LG := ABridge.ToGraph;
      LP := ABridge.ToPort;
      LR := ABridge.ToRoleName;
    end;
    if LG <> AGraph then Exit(False);
    if (LP <> APort) and (not PortsAreCompatible(LP, APort)) then Exit(False);
    if (Trim(ARole) <> '') and (Trim(LR) <> '') and
       (LowerCase(Trim(ARole)) <> LowerCase(Trim(LR))) then
      Exit(False);
    Result := True;
  end;

var
  BI, NI, K, LBrIdx: Integer;
  N: TBehaviorNode;
  LBr: TMusicalBridgeSpec;
  LMatchFrom, LMatchTo, LWatchMatch: Boolean;
begin
  AError := '';
  AOffendingId := '';
  for K := 0 to High(ABridges) do
    if not ValidateBridgeSpec(ABridges[K], AError) then
    begin
      AOffendingId := ABridges[K].BridgeId;
      Exit(False);
    end;

  for BI := 0 to High(ABehaviors) do
    for NI := 0 to High(ABehaviors[BI].Nodes) do
    begin
      N := ABehaviors[BI].Nodes[NI];
      if not (N.Kind in [bkAtom, bkRequirement]) then Continue;
      if Trim(N.BridgeId) <> '' then
      begin
        LBrIdx := -1;
        for K := 0 to High(ABridges) do
          if ABridges[K].BridgeId = N.BridgeId then
          begin
            LBrIdx := K;
            Break;
          end;
        if LBrIdx < 0 then
        begin
          AOffendingId := N.BridgeId;
          AError := Format('Behavior "%s" references undeclared bridge "%s"',
            [N.NodeId, N.BridgeId]);
          Exit(False);
        end;
        LBr := ABridges[LBrIdx];
        LMatchFrom := MatchesBridgeEndpoint(LBr, N.TargetGraph, N.TargetPort, N.TargetRoleName, True);
        LMatchTo := MatchesBridgeEndpoint(LBr, N.TargetGraph, N.TargetPort, N.TargetRoleName, False);
        if (not LMatchFrom) and (not LMatchTo) then
        begin
          AOffendingId := N.BridgeId;
          AError := Format('Behavior "%s" target %s.%s(%s) does not match endpoints of bridge "%s"',
            [N.NodeId, GraphPurposeName(N.TargetGraph), EdgePortName(N.TargetPort),
             N.TargetRoleName, N.BridgeId]);
          Exit(False);
        end;
        if N.HasWatch then
        begin
          LWatchMatch :=
            (LMatchFrom and MatchesBridgeEndpoint(LBr, N.WatchGraph, N.WatchPort, N.WatchRoleName, False)) or
            (LMatchTo and MatchesBridgeEndpoint(LBr, N.WatchGraph, N.WatchPort, N.WatchRoleName, True));
          if not LWatchMatch then
          begin
            AOffendingId := N.BridgeId;
            AError := Format('Behavior "%s" watch %s.%s(%s) does not match peer endpoint of bridge "%s"',
              [N.NodeId, GraphPurposeName(N.WatchGraph), EdgePortName(N.WatchPort),
               N.WatchRoleName, N.BridgeId]);
            Exit(False);
          end;
        end;
      end
      else if N.HasWatch then
      begin
        if not PortsAreCompatible(N.WatchPort, N.TargetPort) then
        begin
          AOffendingId := N.NodeId;
          AError := Format('Behavior "%s" connects incompatible ports %s -> %s',
            [N.NodeId, EdgePortName(N.WatchPort), EdgePortName(N.TargetPort)]);
          Exit(False);
        end;
      end;
    end;

  Result := True;
end;

function ScopeAll: TBehaviorScope;
begin
  Result := Default(TBehaviorScope);
end;

function ScopeSection(const ASectionName: String): TBehaviorScope;
begin
  Result := Default(TBehaviorScope);
  Result.HasSection := True;
  Result.SectionName := ASectionName;
end;

function ScopeBars(const AStartBar, AEndBar: Integer): TBehaviorScope;
begin
  Result := Default(TBehaviorScope);
  Result.HasBarRange := True;
  Result.StartBar := AStartBar;
  Result.EndBar := AEndBar;
end;

function ScopePhrase(const APhraseIndex: Integer): TBehaviorScope;
begin
  Result := Default(TBehaviorScope);
  Result.HasPhraseIndex := True;
  Result.PhraseIndex := APhraseIndex;
end;

function ScopeMatchesContext(const AScope: TBehaviorScope; const ACtx: TBehaviorEvalContext): Boolean;
begin
  if AScope.HasSection and (LowerCase(AScope.SectionName) <> LowerCase(ACtx.SectionName)) then
    Exit(False);
  if AScope.HasBarRange and ((ACtx.BarIndex < AScope.StartBar) or (ACtx.BarIndex > AScope.EndBar)) then
    Exit(False);
  if AScope.HasPhraseIndex and (ACtx.PhraseIndex <> AScope.PhraseIndex) then
    Exit(False);
  if AScope.HasRelationId and (AScope.RelationId <> '') and (AScope.RelationId <> ACtx.RelationId) then
    Exit(False);
  if AScope.HasRoleName and (Trim(AScope.RoleName) <> '') and
     (LowerCase(Trim(AScope.RoleName)) <> LowerCase(Trim(ACtx.RoleName))) then
    Exit(False);
  Result := True;
end;

procedure RecordPlanHistory(var AHistory: TBehaviorPlanHistory; const AKey: String;
  const ABarIndex: Integer; const ADelta: Integer);
var
  I, N: Integer;
begin
  for I := 0 to High(AHistory) do
    if AHistory[I].Key = AKey then
    begin
      Inc(AHistory[I].Count, ADelta);
      AHistory[I].LastBar := ABarIndex;
      Exit;
    end;
  N := Length(AHistory);
  SetLength(AHistory, N + 1);
  AHistory[N].Key := AKey;
  AHistory[N].Count := ADelta;
  AHistory[N].LastBar := ABarIndex;
end;

function PlanHistoryCount(const AHistory: TBehaviorPlanHistory; const AKey: String): Integer;
var
  I: Integer;
begin
  for I := 0 to High(AHistory) do
    if AHistory[I].Key = AKey then
      Exit(AHistory[I].Count);
  Result := 0;
end;

function MakeBridgeSpec(const ABridgeId, ALabel: String;
  const AFromGraph: TMusicalGraphPurpose; const AFromPort: TMusicalEdgePort; const AFromRole: String;
  const AToGraph: TMusicalGraphPurpose; const AToPort: TMusicalEdgePort; const AToRole: String;
  const AOrigin: TRelationshipOrigin; const AEnabled: Boolean): TMusicalBridgeSpec;
begin
  Result := Default(TMusicalBridgeSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  Result.BridgeId := ABridgeId;
  Result.LabelText := ALabel;
  Result.FromGraph := AFromGraph;
  Result.FromPort := AFromPort;
  Result.FromRoleName := AFromRole;
  Result.ToGraph := AToGraph;
  Result.ToPort := AToPort;
  Result.ToRoleName := AToRole;
  Result.Origin := AOrigin;
  Result.Enabled := AEnabled;
  Result.Scope := ScopeAll;
end;

procedure AddBridgePairRule(var ABridge: TMusicalBridgeSpec;
  const ARuleId, AFromKey, AToKey: String; const AAllowed: Boolean;
  const AReason: String; const AOrigin: TRelationshipOrigin);
var
  N: Integer;
begin
  N := Length(ABridge.CompatibilityRules);
  SetLength(ABridge.CompatibilityRules, N + 1);
  ABridge.CompatibilityRules[N].RuleId := ARuleId;
  ABridge.CompatibilityRules[N].FromCandidateKey := AFromKey;
  ABridge.CompatibilityRules[N].ToCandidateKey := AToKey;
  ABridge.CompatibilityRules[N].Allowed := AAllowed;
  ABridge.CompatibilityRules[N].Reason := AReason;
  ABridge.CompatibilityRules[N].Origin := AOrigin;
end;

function CopyNodeDeep(const ANode: TBehaviorNode; const AOffset: Integer): TBehaviorNode;
var
  I: Integer;
begin
  Result := ANode;
  SetLength(Result.ChildIndices, Length(ANode.ChildIndices));
  for I := 0 to High(ANode.ChildIndices) do
    Result.ChildIndices[I] := ANode.ChildIndices[I] + AOffset;
end;

function AppendSubtree(var ADest: TBehaviorNodes; const ASrc: TMusicalBehaviorSpec): Integer;
var
  LBase, I: Integer;
begin
  if Length(ASrc.Nodes) = 0 then Exit(-1);
  LBase := Length(ADest);
  SetLength(ADest, LBase + Length(ASrc.Nodes));
  for I := 0 to High(ASrc.Nodes) do
    ADest[LBase + I] := CopyNodeDeep(ASrc.Nodes[I], LBase);
  Result := LBase + ASrc.RootIndex;
end;

function BehaviorAtom(const AId, ALabel: String;
  const ATargetGraph: TMusicalGraphPurpose; const ATargetPort: TMusicalEdgePort;
  const ATargetRole, ATargetCandidateKey: String;
  const ADeltaMilli: Int64; const AEvidenceId: String;
  const AOrigin: TRelationshipOrigin; const ASourceSpan: String;
  const ABridgeId: String; const AHasWatch: Boolean;
  const AWatchGraph: TMusicalGraphPurpose; const AWatchPort: TMusicalEdgePort;
  const AWatchRole, AWatchCandidateKey: String): TMusicalBehaviorSpec;
var
  N: TBehaviorNode;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  N := Default(TBehaviorNode);
  N.NodeId := AId;
  N.Kind := bkAtom;
  N.LabelText := ALabel;
  N.Origin := AOrigin;
  N.BridgeId := ABridgeId;
  N.TargetGraph := ATargetGraph;
  N.TargetPort := ATargetPort;
  N.TargetRoleName := ATargetRole;
  N.TargetCandidateKey := ATargetCandidateKey;
  N.HasWatch := AHasWatch;
  N.WatchGraph := AWatchGraph;
  N.WatchPort := AWatchPort;
  N.WatchRoleName := AWatchRole;
  N.WatchCandidateKey := AWatchCandidateKey;
  N.DeltaMilli := ADeltaMilli;
  if AEvidenceId <> '' then
    N.EvidenceId := AEvidenceId
  else
    N.EvidenceId := AId;
  N.SourceSpan := ASourceSpan;
  N.ScaleMilli := MilliUnit;
  N.Scope := ScopeAll;
  SetLength(Result.Nodes, 1);
  Result.Nodes[0] := N;
  Result.RootIndex := 0;
end;

function BehaviorRequirement(const AId, ALabel: String;
  const AReqKind: TRequirementKind;
  const ATargetGraph: TMusicalGraphPurpose; const ATargetPort: TMusicalEdgePort;
  const ATargetRole, ATargetCandidateKey: String;
  const AReason: String; const AOrigin: TRelationshipOrigin;
  const ABridgeId: String; const AHasWatch: Boolean;
  const AWatchGraph: TMusicalGraphPurpose; const AWatchPort: TMusicalEdgePort;
  const AWatchRole, AWatchCandidateKey: String): TMusicalBehaviorSpec;
var
  N: TBehaviorNode;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  N := Default(TBehaviorNode);
  N.NodeId := AId;
  N.Kind := bkRequirement;
  N.LabelText := ALabel;
  N.Origin := AOrigin;
  N.BridgeId := ABridgeId;
  N.TargetGraph := ATargetGraph;
  N.TargetPort := ATargetPort;
  N.TargetRoleName := ATargetRole;
  N.TargetCandidateKey := ATargetCandidateKey;
  N.HasWatch := AHasWatch;
  N.WatchGraph := AWatchGraph;
  N.WatchPort := AWatchPort;
  N.WatchRoleName := AWatchRole;
  N.WatchCandidateKey := AWatchCandidateKey;
  N.ReqKind := AReqKind;
  N.ReqReason := AReason;
  N.ScaleMilli := MilliUnit;
  N.Scope := ScopeAll;
  SetLength(Result.Nodes, 1);
  Result.Nodes[0] := N;
  Result.RootIndex := 0;
end;

function BehaviorCombine(const AId, ALabel: String;
  const AChildren: array of TMusicalBehaviorSpec): TMusicalBehaviorSpec;
var
  LRoot: TBehaviorNode;
  I, LIdx, LCount: Integer;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  LRoot := Default(TBehaviorNode);
  LRoot.NodeId := AId;
  LRoot.Kind := bkCombine;
  LRoot.LabelText := ALabel;
  LRoot.Origin := roLearnedCorpus;
  LRoot.ScaleMilli := MilliUnit;
  LRoot.Scope := ScopeAll;
  SetLength(LRoot.ChildIndices, Length(AChildren));
  LCount := 0;
  for I := 0 to High(AChildren) do
  begin
    LIdx := AppendSubtree(Result.Nodes, AChildren[I]);
    if LIdx >= 0 then
    begin
      LRoot.ChildIndices[LCount] := LIdx;
      Inc(LCount);
    end;
  end;
  SetLength(LRoot.ChildIndices, LCount);
  Result.RootIndex := Length(Result.Nodes);
  SetLength(Result.Nodes, Result.RootIndex + 1);
  Result.Nodes[Result.RootIndex] := LRoot;
end;

function BehaviorWithStrength(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AScaleMilli: Int64): TMusicalBehaviorSpec;
var
  LRoot: TBehaviorNode;
  LIdx: Integer;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  LIdx := AppendSubtree(Result.Nodes, AChild);
  LRoot := Default(TBehaviorNode);
  LRoot.NodeId := AId;
  LRoot.Kind := bkScale;
  LRoot.ScaleMilli := AScaleMilli;
  LRoot.Scope := ScopeAll;
  if LIdx >= 0 then
  begin
    SetLength(LRoot.ChildIndices, 1);
    LRoot.ChildIndices[0] := LIdx;
  end;
  Result.RootIndex := Length(Result.Nodes);
  SetLength(Result.Nodes, Result.RootIndex + 1);
  Result.Nodes[Result.RootIndex] := LRoot;
end;

function BehaviorDuring(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AScope: TBehaviorScope): TMusicalBehaviorSpec;
var
  LRoot: TBehaviorNode;
  LIdx: Integer;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  LIdx := AppendSubtree(Result.Nodes, AChild);
  LRoot := Default(TBehaviorNode);
  LRoot.NodeId := AId;
  LRoot.Kind := bkScoped;
  LRoot.Scope := AScope;
  LRoot.ScaleMilli := MilliUnit;
  if LIdx >= 0 then
  begin
    SetLength(LRoot.ChildIndices, 1);
    LRoot.ChildIndices[0] := LIdx;
  end;
  Result.RootIndex := Length(Result.Nodes);
  SetLength(Result.Nodes, Result.RootIndex + 1);
  Result.Nodes[Result.RootIndex] := LRoot;
end;

function BehaviorMuted(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AMuteRequirements: Boolean): TMusicalBehaviorSpec;
var
  LRoot: TBehaviorNode;
  LIdx: Integer;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  LIdx := AppendSubtree(Result.Nodes, AChild);
  LRoot := Default(TBehaviorNode);
  LRoot.NodeId := AId;
  LRoot.Kind := bkMuted;
  LRoot.MuteRequirements := AMuteRequirements;
  LRoot.ScaleMilli := MilliUnit;
  LRoot.Scope := ScopeAll;
  if LIdx >= 0 then
  begin
    SetLength(LRoot.ChildIndices, 1);
    LRoot.ChildIndices[0] := LIdx;
  end;
  Result.RootIndex := Length(Result.Nodes);
  SetLength(Result.Nodes, Result.RootIndex + 1);
  Result.Nodes[Result.RootIndex] := LRoot;
end;

function BehaviorWhenHistory(const AId: String;
  const AChild: TMusicalBehaviorSpec; const AHistoryKey: String;
  const AMinCount: Integer): TMusicalBehaviorSpec;
var
  LRoot: TBehaviorNode;
  LIdx: Integer;
begin
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := MusicalBehaviorFormatVersion;
  LIdx := AppendSubtree(Result.Nodes, AChild);
  LRoot := Default(TBehaviorNode);
  LRoot.NodeId := AId;
  LRoot.Kind := bkWhenHistory;
  LRoot.HistoryKey := AHistoryKey;
  LRoot.HistoryMinCount := AMinCount;
  LRoot.ScaleMilli := MilliUnit;
  LRoot.Scope := ScopeAll;
  if LIdx >= 0 then
  begin
    SetLength(LRoot.ChildIndices, 1);
    LRoot.ChildIndices[0] := LIdx;
  end;
  Result.RootIndex := Length(Result.Nodes);
  SetLength(Result.Nodes, Result.RootIndex + 1);
  Result.Nodes[Result.RootIndex] := LRoot;
end;

function RebindBehaviorTarget(const ASpec: TMusicalBehaviorSpec;
  const AOldGraph, ANewGraph: TMusicalGraphPurpose;
  const ANewPort: TMusicalEdgePort; const ANewRoleName: String;
  out AError: String): TMusicalBehaviorSpec;
var
  I: Integer;
begin
  AError := '';
  Result := Default(TMusicalBehaviorSpec);
  Result.Version := ASpec.Version;
  Result.RootIndex := ASpec.RootIndex;
  SetLength(Result.Nodes, Length(ASpec.Nodes));
  for I := 0 to High(ASpec.Nodes) do
  begin
    Result.Nodes[I] := CopyNodeDeep(ASpec.Nodes[I], 0);
    if (Result.Nodes[I].Kind in [bkAtom, bkRequirement]) and
       (Result.Nodes[I].TargetGraph = AOldGraph) then
    begin
      if Result.Nodes[I].HasWatch and
         not PortsAreCompatible(Result.Nodes[I].WatchPort, ANewPort) then
      begin
        AError := Format('Cannot rebind %s: watch port %s is incompatible with target port %s',
          [Result.Nodes[I].NodeId, EdgePortName(Result.Nodes[I].WatchPort),
           EdgePortName(ANewPort)]);
        Result := Default(TMusicalBehaviorSpec);
        Exit;
      end;
      Result.Nodes[I].TargetGraph := ANewGraph;
      Result.Nodes[I].TargetPort := ANewPort;
      Result.Nodes[I].TargetRoleName := ANewRoleName;
    end;
  end;
end;

function ScaleMilliValue(const ADeltaMilli, AScaleMilli: Int64): Int64;
begin
  Result := (ADeltaMilli * AScaleMilli) div MilliUnit;
end;

function CompareContrib(const A, B: TSupportContribution): Integer;
begin
  Result := CompareStr(A.DecisionId, B.DecisionId);
  if Result <> 0 then Exit;
  Result := CompareStr(A.CandidateKey, B.CandidateKey);
  if Result <> 0 then Exit;
  Result := CompareStr(A.EvidenceId, B.EvidenceId);
  if Result <> 0 then Exit;
  Result := CompareStr(A.BehaviorId, B.BehaviorId);
  if Result <> 0 then Exit;
  Result := CompareStr(A.BridgeId, B.BridgeId);
end;

procedure CanonicalSortContributions(var AContribs: TSupportContributions);
var
  I, J: Integer;
  LTmp: TSupportContribution;
begin
  { Deterministic insertion sort (portable across FPC and pas2js, fast for small lists). }
  for I := 1 to High(AContribs) do
  begin
    LTmp := AContribs[I];
    J := I - 1;
    while (J >= 0) and (CompareContrib(AContribs[J], LTmp) > 0) do
    begin
      AContribs[J + 1] := AContribs[J];
      Dec(J);
    end;
    AContribs[J + 1] := LTmp;
  end;
end;

function AbsInt64(const V: Int64): Int64;
begin
  if V < 0 then Result := -V else Result := V;
end;

procedure AddUniqueStr(var AArr: TBehaviorStringArray; const S: String);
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

function DeduplicateContributions(const AContribs: TSupportContributions): TSupportContributions;
var
  LSorted: TSupportContributions;
  I, N: Integer;
  LSameKey: Boolean;
begin
  Result := nil;
  if Length(AContribs) = 0 then Exit;
  SetLength(LSorted, Length(AContribs));
  for I := 0 to High(AContribs) do
    LSorted[I] := AContribs[I];
  CanonicalSortContributions(LSorted);

  SetLength(Result, Length(LSorted));
  N := 0;
  for I := 0 to High(LSorted) do
  begin
    LSameKey := (N > 0) and
      (Result[N - 1].DecisionId = LSorted[I].DecisionId) and
      (Result[N - 1].CandidateKey = LSorted[I].CandidateKey) and
      (Result[N - 1].EvidenceId = LSorted[I].EvidenceId);
    if not LSameKey then
    begin
      Result[N] := LSorted[I];
      Result[N].WasDeduplicated := False;
      Result[N].DeduplicatedFromIds := nil;
      Inc(N);
    end
    else
    begin
      { Same underlying observation (DecisionId, CandidateKey, EvidenceId):
        count ONCE. Keep the strongest effective magnitude (tie-break by
        canonical BehaviorId order already established by sort). }
      Result[N - 1].WasDeduplicated := True;
      AddUniqueStr(Result[N - 1].DeduplicatedFromIds, Result[N - 1].BehaviorId);
      AddUniqueStr(Result[N - 1].DeduplicatedFromIds, LSorted[I].BehaviorId);
      if AbsInt64(LSorted[I].EffectiveDeltaMilli) > AbsInt64(Result[N - 1].EffectiveDeltaMilli) then
      begin
        Result[N - 1].EffectiveDeltaMilli := LSorted[I].EffectiveDeltaMilli;
        Result[N - 1].RawDeltaMilli := LSorted[I].RawDeltaMilli;
        Result[N - 1].BehaviorId := LSorted[I].BehaviorId;
        Result[N - 1].BridgeId := LSorted[I].BridgeId;
      end;
    end;
  end;
  SetLength(Result, N);
end;

function SumContributionMilli(const AContribs: TSupportContributions): Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(AContribs) do
    Inc(Result, AContribs[I].EffectiveDeltaMilli);
end;

{ Pure portable escaping for line-based key/value bundle serialization (no fpjson). }
function EscapeField(const S: String): String;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '\': Result := Result + '\\';
      '|': Result := Result + '\|';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
    else
      Result := Result + C;
    end;
  end;
end;

function UnescapeField(const S: String): String;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  I := 1;
  while I <= Length(S) do
  begin
    if (S[I] = '\') and (I < Length(S)) then
    begin
      Inc(I);
      C := S[I];
      case C of
        '\': Result := Result + '\';
        '|': Result := Result + '|';
        'n': Result := Result + #10;
        'r': Result := Result + #13;
      else
        Result := Result + C;
      end;
    end
    else
      Result := Result + S[I];
    Inc(I);
  end;
end;

function SplitEscapedPipe(const ALine: String): TBehaviorStringArray;
var
  I, LCount: Integer;
  LCur: String;
  LEsc: Boolean;
begin
  Result := nil;
  LCount := 0;
  LCur := '';
  LEsc := False;
  for I := 1 to Length(ALine) do
  begin
    if LEsc then
    begin
      LCur := LCur + '\' + ALine[I];
      LEsc := False;
    end
    else if ALine[I] = '\' then
      LEsc := True
    else if ALine[I] = '|' then
    begin
      SetLength(Result, LCount + 1);
      Result[LCount] := UnescapeField(LCur);
      Inc(LCount);
      LCur := '';
    end
    else
      LCur := LCur + ALine[I];
  end;
  if LEsc then LCur := LCur + '\';
  SetLength(Result, LCount + 1);
  Result[LCount] := UnescapeField(LCur);
end;

function EncodeScopeFields(const S: TBehaviorScope): String;
begin
  Result := IntToStr(Ord(S.HasSection)) + ',' + EscapeField(S.SectionName) + ',' +
    IntToStr(Ord(S.HasBarRange)) + ',' + IntToStr(S.StartBar) + ',' + IntToStr(S.EndBar) + ',' +
    IntToStr(Ord(S.HasPhraseIndex)) + ',' + IntToStr(S.PhraseIndex);
  if S.HasRelationId or S.HasRoleName then
    Result := Result + ',' + IntToStr(Ord(S.HasRelationId)) + ',' + EscapeField(S.RelationId) + ',' +
      IntToStr(Ord(S.HasRoleName)) + ',' + EscapeField(S.RoleName);
end;

function DecodeScopeFields(const AText: String): TBehaviorScope;
var
  Parts: array[0..10] of String;
  I, P, LIdx: Integer;
  LCur: String;
begin
  Result := ScopeAll;
  LIdx := 0;
  LCur := '';
  for I := 1 to Length(AText) do
  begin
    if (AText[I] = ',') and (LIdx < 10) then
    begin
      Parts[LIdx] := LCur;
      Inc(LIdx);
      LCur := '';
    end
    else
      LCur := LCur + AText[I];
  end;
  Parts[LIdx] := LCur;
  for P := LIdx + 1 to 10 do Parts[P] := '';
  Result.HasSection := Parts[0] = '1';
  Result.SectionName := UnescapeField(Parts[1]);
  Result.HasBarRange := Parts[2] = '1';
  Result.StartBar := StrToIntDef(Parts[3], 0);
  Result.EndBar := StrToIntDef(Parts[4], 0);
  Result.HasPhraseIndex := Parts[5] = '1';
  Result.PhraseIndex := StrToIntDef(Parts[6], 0);
  if LIdx >= 8 then
  begin
    Result.HasRelationId := Parts[7] = '1';
    Result.RelationId := UnescapeField(Parts[8]);
  end;
  if LIdx >= 10 then
  begin
    Result.HasRoleName := Parts[9] = '1';
    Result.RoleName := UnescapeField(Parts[10]);
  end;
end;

function EncodeIntList(const AArr: array of Integer): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AArr) do
  begin
    if I > 0 then Result := Result + ',';
    Result := Result + IntToStr(AArr[I]);
  end;
end;

function EncodeBehaviorBundleText(const ABundle: TMusicalBehaviorBundle): String;
var
  I, J: Integer;
  B: TMusicalBridgeSpec;
  R: TBridgePairRule;
  S: TMusicalBehaviorSpec;
  N: TBehaviorNode;
  LF: String;
begin
  LF := #10;
  Result := 'PYTHIAN_BEHAVIOR_BUNDLE|v' + IntToStr(MusicalBehaviorFormatVersion) + '|' +
    EscapeField(ABundle.BundleId) + LF;
  for I := 0 to High(ABundle.Bridges) do
  begin
    B := ABundle.Bridges[I];
    Result := Result + 'BRIDGE|' +
      EscapeField(B.BridgeId) + '|' +
      EscapeField(B.LabelText) + '|' +
      GraphPurposeName(B.FromGraph) + '|' +
      EdgePortName(B.FromPort) + '|' +
      EscapeField(B.FromRoleName) + '|' +
      GraphPurposeName(B.ToGraph) + '|' +
      EdgePortName(B.ToPort) + '|' +
      EscapeField(B.ToRoleName) + '|' +
      IntToStr(Ord(B.Enabled)) + '|' +
      RelationshipOriginName(B.Origin) + '|' +
      EncodeScopeFields(B.Scope) + LF;
    for J := 0 to High(B.CompatibilityRules) do
    begin
      R := B.CompatibilityRules[J];
      Result := Result + 'BRIDGE_RULE|' +
        EscapeField(B.BridgeId) + '|' +
        EscapeField(R.RuleId) + '|' +
        EscapeField(R.FromCandidateKey) + '|' +
        EscapeField(R.ToCandidateKey) + '|' +
        IntToStr(Ord(R.Allowed)) + '|' +
        EscapeField(R.Reason) + '|' +
        RelationshipOriginName(R.Origin) + LF;
    end;
  end;
  for I := 0 to High(ABundle.Behaviors) do
  begin
    S := ABundle.Behaviors[I];
    Result := Result + 'BEHAVIOR|' + IntToStr(S.Version) + '|' +
      IntToStr(S.RootIndex) + '|' + IntToStr(Length(S.Nodes)) + LF;
    for J := 0 to High(S.Nodes) do
    begin
      N := S.Nodes[J];
      Result := Result + 'NODE|' +
        EscapeField(N.NodeId) + '|' +
        BehaviorKindName(N.Kind) + '|' +
        EscapeField(N.LabelText) + '|' +
        RelationshipOriginName(N.Origin) + '|' +
        EscapeField(N.BridgeId) + '|' +
        GraphPurposeName(N.TargetGraph) + '|' +
        EdgePortName(N.TargetPort) + '|' +
        EscapeField(N.TargetRoleName) + '|' +
        EscapeField(N.TargetCandidateKey) + '|' +
        IntToStr(Ord(N.HasWatch)) + '|' +
        GraphPurposeName(N.WatchGraph) + '|' +
        EdgePortName(N.WatchPort) + '|' +
        EscapeField(N.WatchRoleName) + '|' +
        EscapeField(N.WatchCandidateKey) + '|' +
        IntToStr(N.DeltaMilli) + '|' +
        EscapeField(N.EvidenceId) + '|' +
        EscapeField(N.SourceSpan) + '|' +
        RequirementKindName(N.ReqKind) + '|' +
        EscapeField(N.ReqReason) + '|' +
        IntToStr(N.ScaleMilli) + '|' +
        EncodeScopeFields(N.Scope) + '|' +
        IntToStr(Ord(N.MuteRequirements)) + '|' +
        EscapeField(N.HistoryKey) + '|' +
        IntToStr(N.HistoryMinCount) + '|' +
        EncodeIntList(N.ChildIndices) + LF;
    end;
  end;
end;

function DecodeBehaviorBundleText(const AText: String;
  out ABundle: TMusicalBehaviorBundle; out AError: String): Boolean;
var
  I, LPos, LStart, LBehIdx, LNodeIdx, LBrIdx, K, LChPos, LChCount: Integer;
  LLine, LTag, LChText, LTok: String;
  LF: TBehaviorStringArray;
  B: TMusicalBridgeSpec;
  R: TBridgePairRule;
  N: TBehaviorNode;
  LHasHeader: Boolean;
begin
  ABundle := Default(TMusicalBehaviorBundle);
  ABundle.Version := MusicalBehaviorFormatVersion;
  AError := '';
  LHasHeader := False;
  LBehIdx := -1;
  LNodeIdx := 0;

  LStart := 1;
  while LStart <= Length(AText) do
  begin
    LPos := LStart;
    while (LPos <= Length(AText)) and (AText[LPos] <> #10) do Inc(LPos);
    LLine := Copy(AText, LStart, LPos - LStart);
    if (Length(LLine) > 0) and (LLine[Length(LLine)] = #13) then
      LLine := Copy(LLine, 1, Length(LLine) - 1);
    LStart := LPos + 1;
    if Trim(LLine) = '' then Continue;

    LF := SplitEscapedPipe(LLine);
    if Length(LF) = 0 then Continue;
    LTag := LF[0];

    if LTag = 'PYTHIAN_BEHAVIOR_BUNDLE' then
    begin
      if (Length(LF) < 3) or (LF[1] <> 'v' + IntToStr(MusicalBehaviorFormatVersion)) then
      begin
        AError := 'Unsupported behavior bundle header/version';
        Exit(False);
      end;
      ABundle.Version := MusicalBehaviorFormatVersion;
      ABundle.BundleId := LF[2];
      LHasHeader := True;
    end
    else if LTag = 'BRIDGE' then
    begin
      if Length(LF) < 12 then begin AError := 'Truncated BRIDGE record'; Exit(False); end;
      B := Default(TMusicalBridgeSpec);
      B.Version := MusicalBehaviorFormatVersion;
      B.BridgeId := LF[1];
      B.LabelText := LF[2];
      if not TryParseGraphPurpose(LF[3], B.FromGraph) or
         not TryParseEdgePort(LF[4], B.FromPort) or
         not TryParseGraphPurpose(LF[6], B.ToGraph) or
         not TryParseEdgePort(LF[7], B.ToPort) or
         not TryParseRelationshipOrigin(LF[10], B.Origin) then
      begin
        AError := 'Invalid enum in BRIDGE ' + B.BridgeId;
        Exit(False);
      end;
      B.FromRoleName := LF[5];
      B.ToRoleName := LF[8];
      B.Enabled := LF[9] = '1';
      B.Scope := DecodeScopeFields(LF[11]);
      LBrIdx := Length(ABundle.Bridges);
      SetLength(ABundle.Bridges, LBrIdx + 1);
      ABundle.Bridges[LBrIdx] := B;
    end
    else if LTag = 'BRIDGE_RULE' then
    begin
      if Length(LF) < 8 then begin AError := 'Truncated BRIDGE_RULE record'; Exit(False); end;
      LBrIdx := -1;
      for I := 0 to High(ABundle.Bridges) do
        if ABundle.Bridges[I].BridgeId = LF[1] then begin LBrIdx := I; Break; end;
      if LBrIdx < 0 then begin AError := 'Unknown bridge in BRIDGE_RULE: ' + LF[1]; Exit(False); end;
      R := Default(TBridgePairRule);
      R.RuleId := LF[2];
      R.FromCandidateKey := LF[3];
      R.ToCandidateKey := LF[4];
      R.Allowed := LF[5] = '1';
      R.Reason := LF[6];
      if not TryParseRelationshipOrigin(LF[7], R.Origin) then
      begin
        AError := 'Invalid origin in BRIDGE_RULE';
        Exit(False);
      end;
      AddBridgePairRule(ABundle.Bridges[LBrIdx], R.RuleId, R.FromCandidateKey,
        R.ToCandidateKey, R.Allowed, R.Reason, R.Origin);
    end
    else if LTag = 'BEHAVIOR' then
    begin
      if Length(LF) < 4 then begin AError := 'Truncated BEHAVIOR record'; Exit(False); end;
      LBehIdx := Length(ABundle.Behaviors);
      SetLength(ABundle.Behaviors, LBehIdx + 1);
      ABundle.Behaviors[LBehIdx] := Default(TMusicalBehaviorSpec);
      ABundle.Behaviors[LBehIdx].Version := StrToIntDef(LF[1], MusicalBehaviorFormatVersion);
      ABundle.Behaviors[LBehIdx].RootIndex := StrToIntDef(LF[2], 0);
      SetLength(ABundle.Behaviors[LBehIdx].Nodes, StrToIntDef(LF[3], 0));
      LNodeIdx := 0;
    end
    else if LTag = 'NODE' then
    begin
      if (LBehIdx < 0) or (Length(LF) < 26) or
         (LNodeIdx > High(ABundle.Behaviors[LBehIdx].Nodes)) then
      begin
        AError := 'Malformed NODE record';
        Exit(False);
      end;
      N := Default(TBehaviorNode);
      N.NodeId := LF[1];
      if not TryParseBehaviorKind(LF[2], N.Kind) or
         not TryParseRelationshipOrigin(LF[4], N.Origin) or
         not TryParseGraphPurpose(LF[6], N.TargetGraph) or
         not TryParseEdgePort(LF[7], N.TargetPort) or
         not TryParseGraphPurpose(LF[11], N.WatchGraph) or
         not TryParseEdgePort(LF[12], N.WatchPort) or
         not TryParseRequirementKind(LF[18], N.ReqKind) then
      begin
        AError := 'Invalid enum in NODE ' + N.NodeId;
        Exit(False);
      end;
      N.LabelText := LF[3];
      N.BridgeId := LF[5];
      N.TargetRoleName := LF[8];
      N.TargetCandidateKey := LF[9];
      N.HasWatch := LF[10] = '1';
      N.WatchRoleName := LF[13];
      N.WatchCandidateKey := LF[14];
      N.DeltaMilli := StrToInt64Def(LF[15], 0);
      N.EvidenceId := LF[16];
      N.SourceSpan := LF[17];
      N.ReqReason := LF[19];
      N.ScaleMilli := StrToInt64Def(LF[20], MilliUnit);
      N.Scope := DecodeScopeFields(LF[21]);
      N.MuteRequirements := LF[22] = '1';
      N.HistoryKey := LF[23];
      N.HistoryMinCount := StrToIntDef(LF[24], 1);
      LChText := Trim(LF[25]);
      if LChText <> '' then
      begin
        LChPos := 1;
        LChCount := 0;
        while LChPos <= Length(LChText) do
        begin
          K := LChPos;
          while (K <= Length(LChText)) and (LChText[K] <> ',') do Inc(K);
          LTok := Copy(LChText, LChPos, K - LChPos);
          SetLength(N.ChildIndices, LChCount + 1);
          N.ChildIndices[LChCount] := StrToIntDef(LTok, 0);
          Inc(LChCount);
          LChPos := K + 1;
        end;
      end;
      ABundle.Behaviors[LBehIdx].Nodes[LNodeIdx] := N;
      Inc(LNodeIdx);
    end
    else
    begin
      AError := 'Unknown behavior bundle tag: ' + LTag;
      Exit(False);
    end;
  end;

  if not LHasHeader then
  begin
    AError := 'Missing PYTHIAN_BEHAVIOR_BUNDLE header';
    Exit(False);
  end;
  Result := True;
end;

end.
