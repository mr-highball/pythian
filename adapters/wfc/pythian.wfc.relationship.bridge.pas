(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.relationship.bridge;

{$mode delphi}
{$H+}

{ Stage R3.1 / Fifth-Review Authoritative Bridges:
  Live Phrase <-> Arrangement Visible Bridge Negotiation.
  Connects Graph 3 (Phrase / Motif Reply) and Graph 2 (Production Arrangement)
  through first-class Stage R2 Bridges and Composable Behaviors using sparse
  compatible candidates (never a blind boolean flag).

  Guarantees:
  - Exact RelationId directives filter/select donors BEFORE highest-similarity
    tie-breaking and forward RequiredExampleIndex / PreferredExampleIndex into
    SolveMotifReply so required donors hold across 100% of seeds.
  - Both CallBar and AnswerBar operator pins participate in WFC negotiation:
    pinned call-bar or answer-bar arc_drop yields on soft preference and returns
    nsProvenContradiction on operator requirement BEFORE PlanMotifReplies.
  - Canonical global phrase and bar coordinates survive multi-chapter seams
    (bar 64+) without local/global pin mismatches.
  - Explicit wcsMute mutes soft bridge support without dropping hard operator
    locks or forbidding the underlying musical cell.
  - Saved child-style BehaviorBundleText decodes and merges directly into
    SolveNegotiatedGraphs (invalid bundle wiring returns nsInvalidWiring).
  - Unmatched required relationship directives fail loudly (nsProvenContradiction).
  - Zero genre branches, zero named-track tuning, zero edits to vendor/wfc/src/. }

interface

uses
  SysUtils,
  Math,
  pythian.music.proposal,
  pythian.music.directions,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook,
  pythian.wfc.behavior.negotiate;

type
  TReplyNegotiatedDecision = record
    PhraseIndex: Integer;        // chapter-local phrase index (0..High(APhrase.Phrases))
    GlobalPhraseIndex: Integer;  // global piece phrase index (AFirstBar div 2 + PhraseIndex)
    MotifSlot: Integer;
    ExampleIndex: Integer;
    RequiredExampleIndex: Integer;  // -1 unless operator required/locked exact donor
    PreferredExampleIndex: Integer; // -1 unless operator preferred exact donor
    DonorPreferenceWeights: TDonorPreferenceWeights; // canonical aggregated per-donor preference strength
    ForbiddenExamplesMask: Cardinal; // bit I set when donor example I is explicitly forbidden
    CallBar: Integer;            // chapter-local call bar
    AnswerBar: Integer;          // chapter-local answer bar
    GlobalCallBar: Integer;      // global piece call bar
    GlobalAnswerBar: Integer;    // global piece answer bar
    RelationId: String;
    AvailableDonorRelIds: TBehaviorStringArray;
    Link: TReplyLink;
    Status: TNegotiationStatus;
    ReplyIntent: TMotifReplyIntent;
    BridgeMuted: Boolean;
    OpenedAnswerBar: Boolean;
    OpenedCallBar: Boolean;
    ReconsiderDensity: Boolean;
    YieldedToPin: Boolean;
    RequiredByOperator: Boolean;
    ExplicitlyTargetedByOperator: Boolean;
    ConflictDetail: String;
    ConflictingRules: TBehaviorStringArray;
    ChosenArc: TProductionArcKind;
    ChosenCallArc: TProductionArcKind;
    RestBeforeAnswerRole: String;
    RestBeforeAnswerSteps: Integer;
    RestBeforeAnswerRequired: Boolean;
    RestBeforeAnswerActive: Boolean;
    Bridge: TMusicalBridgeSpec;
    Trace: TVariableDecisionTrace;
  end;
  TReplyNegotiatedDecisions = array of TReplyNegotiatedDecision;

  TReplyNegotiationBundle = record
    Enabled: Boolean;
    Status: TNegotiationStatus;
    ConflictDetail: String;
    ConflictingRules: TBehaviorStringArray;
    Decisions: TReplyNegotiatedDecisions;
    ArcRequests: TProductionReplyArcRequests;
    Bridges: TMusicalBridgeSpecs;
  end;

function NegotiatePhraseArrangementReplies(
  const AFirstBar: Int64;
  const AProd: TProductionPlan;
  const APhrase: TPhrasePlan;
  const AMotifs: TLearnedMotifBank;
  const ALearnedProd: TLearnedProductionCorpus;
  const AOperatorPins: TProductionBarPins;
  const ADirections: TCompositionDirections;
  const ATotalCells: Int64;
  const ASeed: Cardinal;
  const AMaxSearchSteps: Integer = 128): TReplyNegotiationBundle;

function FindNegotiatedReplyForPhrase(const ABundle: TReplyNegotiationBundle;
  const APhraseIndex: Integer; out ADec: TReplyNegotiatedDecision): Boolean;

implementation

function HasOperatorBarArcPin(const APins: TProductionBarPins;
  const AGlobalBar: Int64; out AArcTok: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  AArcTok := '';
  for I := 0 to High(APins) do
    if (APins[I].BarIndex = AGlobalBar) and (APins[I].ArcToken <> '') then
    begin
      AArcTok := APins[I].ArcToken;
      Exit(True);
    end;
end;

function PickOpenArcForBar(const AProd: TProductionPlan;
  const ALearned: TLearnedProductionCorpus;
  const ACallBar, AAnsBar: Integer): TProductionArcKind;
var
  LBestW: Double;
  A: TProductionArcKind;
begin
  { If the target bar is ALREADY a compatible non-drop arc, preserve it so the
    bridge evaluates against the exact legal candidate in bar_arc's domain. }
  if (AAnsBar >= 0) and (AAnsBar <= High(AProd.Bars)) and
     (AProd.Bars[AAnsBar].Arc <> pakDrop) then
    Exit(AProd.Bars[AAnsBar].Arc);
  { Otherwise keep phrase continuity with the call bar if non-drop. }
  if (ACallBar >= 0) and (ACallBar <= High(AProd.Bars)) and
     (AProd.Bars[ACallBar].Arc <> pakDrop) and
     (AProd.Bars[ACallBar].Arc <> pakIntro) then
    Exit(AProd.Bars[ACallBar].Arc);

  { Otherwise consult measured corpus arc distribution (non-drop), falling back
    to pakPulse only when corpus weights are absent. }
  Result := pakPulse;
  LBestW := -1.0;
  if ALearned.Valid then
  begin
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if A in [pakDrop, pakIntro, pakResolve] then Continue;
      if (Ord(A) <= High(ALearned.ArcWeights)) and (ALearned.ArcWeights[Ord(A)] > LBestW) then
      begin
        LBestW := ALearned.ArcWeights[Ord(A)];
        Result := A;
      end;
    end;
  end;
end;

function DirectiveRoleMatchesAnswer(const ADir: TRelationshipDirective): Boolean;
var
  LR: String;
begin
  if ADir.Kind <> rdkAnswerReturn then Exit(True);
  LR := LowerCase(Trim(ADir.RoleName));
  Result := (LR = '') or (LR = 'lead') or (LR = 'voice:lead');
end;

function DirectiveMatchesPhraseScope(const ADir: TRelationshipDirective;
  const AGlobalStartBar, AGlobalEndBar, AGlobalPhraseIdx: Integer): Boolean;
var
  LPhrStartCell, LPhrEndCell: Integer;
begin
  if not DirectiveRoleMatchesAnswer(ADir) then Exit(False);
  if (ADir.PhraseIndex >= 0) and (ADir.PhraseIndex <> AGlobalPhraseIdx) then Exit(False);
  if (ADir.StartBar >= 0) and (ADir.EndBar >= ADir.StartBar) then
    if (AGlobalEndBar < ADir.StartBar) or (AGlobalStartBar > ADir.EndBar) then
      Exit(False);
  if ADir.HasCellBounds and (ADir.StartCell >= 0) and (ADir.EndCell >= ADir.StartCell) then
  begin
    LPhrStartCell := AGlobalPhraseIdx * 16;
    LPhrEndCell := LPhrStartCell + 15;
    if (LPhrEndCell < ADir.StartCell) or (LPhrStartCell > ADir.EndCell) then
      Exit(False);
  end;
  Result := True;
end;

function DirectiveMatchesReplyRole(const ADir: TRelationshipDirective): Boolean;
var
  LRole: String;
begin
  LRole := LowerCase(Trim(ADir.RoleName));
  Result := (LRole = '') or (LRole = 'lead') or (LRole = 'voice:lead');
end;

function DirectiveMatchesAnswerCells(const ADir: TRelationshipDirective;
  const AGlobalPhraseIdx: Integer; const ALink: TReplyLink): Boolean;
var
  LAnsS, LAnsE: Integer;
begin
  if (ADir.Kind <> rdkAnswerReturn) or (not ADir.HasCellBounds) or
     (ADir.StartCell < 0) or (ADir.EndCell < ADir.StartCell) then
    Exit(True);
  if ALink.Span <= 0 then Exit(False);
  LAnsS := AGlobalPhraseIdx * 16 + ALink.Second;
  LAnsE := LAnsS + ALink.Span - 1;
  Result := (ADir.StartCell <= LAnsS) and (ADir.EndCell >= LAnsE);
end;

function CanonicalDirectiveKey(const ADir: TRelationshipDirective): String;
begin
  Result := Format('%s|%s|%d|%d|%d|%d|%d|%d|%d|%d|%s|%s', [
    LowerCase(Trim(ADir.Origin)),
    Trim(ADir.RelationId),
    Ord(ADir.Kind),
    Ord(ADir.Strength),
    ADir.Weight,
    ADir.PhraseIndex,
    ADir.StartBar,
    ADir.EndBar,
    ADir.StartCell,
    ADir.EndCell,
    LowerCase(Trim(ADir.RoleName)),
    Trim(ADir.LabelText)]);
end;

function DirectiveMatchesPhrase(const ADir: TRelationshipDirective;
  const AGlobalStartBar, AGlobalEndBar, AGlobalPhraseIdx: Integer;
  const ARelId: String): Boolean;
begin
  if not DirectiveMatchesPhraseScope(ADir, AGlobalStartBar, AGlobalEndBar, AGlobalPhraseIdx) then
    Exit(False);
  if (ADir.RelationId <> '') and (ADir.RelationId <> ARelId) then Exit(False);
  Result := True;
end;

function DirectiveTargetsChapter(const ADir: TRelationshipDirective;
  const AFirstBar: Int64; const AProdBarCount, APhraseCount: Integer;
  const ATotalCells: Int64): Boolean;
var
  LChapEndBar, LFirstPhrase, LLastPhrase, LChapStartCell, LChapEndCell: Integer;
begin
  if (AProdBarCount <= 0) or (APhraseCount <= 0) then Exit(False);
  { On chapter 0, a directive pointing completely past the entire piece's
    bounds must still be checked so impossible phrase 99 requirements fail loudly! }
  if (AFirstBar = 0) and (ATotalCells > 0) then
  begin
    if (ADir.PhraseIndex >= 0) and (Int64(ADir.PhraseIndex) * 16 >= ATotalCells) then
      Exit(True);
    if ADir.HasCellBounds and (ADir.StartCell >= 0) and (Int64(ADir.StartCell) >= ATotalCells) then
      Exit(True);
  end;
  LChapEndBar := Integer(AFirstBar) + AProdBarCount - 1;
  LFirstPhrase := Integer(AFirstBar div 2);
  LLastPhrase := LFirstPhrase + APhraseCount - 1;
  if (ADir.PhraseIndex >= 0) and
     ((ADir.PhraseIndex < LFirstPhrase) or (ADir.PhraseIndex > LLastPhrase)) then
    Exit(False);
  if (ADir.StartBar >= 0) and (ADir.EndBar >= ADir.StartBar) and
     ((ADir.EndBar < Integer(AFirstBar)) or (ADir.StartBar > LChapEndBar)) then
    Exit(False);
  if ADir.HasCellBounds and (ADir.StartCell >= 0) and (ADir.EndCell >= ADir.StartCell) then
  begin
    LChapStartCell := Integer(AFirstBar) * 8;
    LChapEndCell := (LChapEndBar + 1) * 8 - 1;
    if (ADir.EndCell < LChapStartCell) or (ADir.StartCell > LChapEndCell) then
      Exit(False);
  end;
  Result := True;
end;

function RebindSavedBehaviorForReply(const ASpec: TMusicalBehaviorSpec;
  const AReplyBridgeId: String; const ACtx: TBehaviorEvalContext;
  const AHasPreRestVar: Boolean;
  const APreRestRole: String; out AOut: TMusicalBehaviorSpec): Boolean;
var
  I, LP1, LP2: Integer;
  LNode: TBehaviorNode;
  LAnyUsable: Boolean;
  LEvRel, LReqRel, LRole: String;
begin
  AOut := ASpec;
  SetLength(AOut.Nodes, Length(ASpec.Nodes));
  LAnyUsable := False;
  for I := 0 to High(ASpec.Nodes) do
  begin
    LNode := ASpec.Nodes[I];
    { Enforce explicit scope constraints (phrase, bars, section, relation_id, role)
      on BOTH bkScoped wrappers AND leaf nodes so a saved child behavior never
      leaks across unrelated phrases, bars, roles, or recordings! }
    if (LNode.Kind = bkScoped) or LNode.Scope.HasSection or LNode.Scope.HasBarRange or
       LNode.Scope.HasPhraseIndex or LNode.Scope.HasRelationId or LNode.Scope.HasRoleName then
    begin
      if not ScopeMatchesContext(LNode.Scope, ACtx) then
        Exit(False);
    end;
    if LNode.Kind in [bkAtom, bkRequirement] then
    begin
      { Guard legacy or explicit kept:<relation_id> evidence/reason tags against
        leaking onto a different recording or relation_id! }
      if Copy(LNode.EvidenceId, 1, 5) = 'kept:' then
      begin
        LEvRel := Trim(Copy(LNode.EvidenceId, 6, MaxInt));
        if (LEvRel <> '') and (LEvRel <> ACtx.RelationId) then
          Exit(False);
      end;
      if (LNode.Kind = bkRequirement) and (Pos('Kept child discovery lock (', LNode.ReqReason) = 1) then
      begin
        LP1 := Pos('(', LNode.ReqReason);
        LP2 := Pos(')', LNode.ReqReason);
        if (LP1 > 0) and (LP2 > LP1 + 1) then
        begin
          LReqRel := Trim(Copy(LNode.ReqReason, LP1 + 1, LP2 - LP1 - 1));
          if (LReqRel <> '') and (LReqRel <> ACtx.RelationId) then
            Exit(False);
        end;
      end;
      if (LNode.TargetGraph = mgpPhrase) and (LNode.TargetPort = mepReturnWindow) then
      begin
        LRole := LowerCase(Trim(LNode.TargetRoleName));
        if (LRole <> '') and (LRole <> 'lead') and (LRole <> 'voice:lead') then
          Exit(False);
        LAnyUsable := True;
        if (LNode.BridgeId = '') or (LNode.BridgeId = 'br_reply_template') then
          LNode.BridgeId := AReplyBridgeId;
      end
      else if (LNode.TargetGraph = mgpArrangement) and (LNode.TargetPort = mepArcOptions) then
      begin
        LAnyUsable := True;
        if (LNode.BridgeId = '') or (LNode.BridgeId = 'br_reply_template') then
          LNode.BridgeId := AReplyBridgeId;
      end
      else if AHasPreRestVar and (LNode.TargetGraph = mgpHarmony) and
              (LNode.TargetPort = mepSpaceInput) and
              ((LNode.TargetRoleName = '') or (LNode.TargetRoleName = APreRestRole)) then
      begin
        LAnyUsable := True;
        LNode.TargetRoleName := APreRestRole;
        if LNode.BridgeId = 'br_reply_template' then
          LNode.BridgeId := '';
      end
      else
        Exit(False);
    end;
    AOut.Nodes[I] := LNode;
  end;
  Result := LAnyUsable;
end;

function NegotiatePhraseArrangementReplies(
  const AFirstBar: Int64;
  const AProd: TProductionPlan;
  const APhrase: TPhrasePlan;
  const AMotifs: TLearnedMotifBank;
  const ALearnedProd: TLearnedProductionCorpus;
  const AOperatorPins: TProductionBarPins;
  const ADirections: TCompositionDirections;
  const ATotalCells: Int64;
  const ASeed: Cardinal;
  const AMaxSearchSteps: Integer): TReplyNegotiationBundle;
var
  P, I, J, D, DC, B, LSlot, LBestEx, LBestSim, LCallBar, LAnsBar, LMaxActive, LIdx, LReqIdx: Integer;
  LGlobalPhrase, LGlobalStartBar, LGlobalEndBar, LGlobalCallBar, LGlobalAnsBar: Integer;
  LReqEx, LPrefEx, LNonForbCount, LKeptWeight, LTmpIdx, LBestPrefW: Integer;
  LForbidMask: Cardinal;
  LFullAllowed, LLate: THookSteps;
  LElig, LOpenElig: TMotifReplyEligibility;
  LExRelIds: array of String;
  LExEligible, LExNeedsLift, LExForbidden: array of Boolean;
  LDonorPrefOp, LDonorPrefKept, LDonorPrefTotal: TDonorPreferenceWeights;
  LCanonOrder: array of Integer;
  LCanonKeys: array of String;
  LSeenPrefKeys: array of String;
  LAvailRelIds: TBehaviorStringArray;
  LDirMatched: array of Boolean;
  LLink, LCandLink: TReplyLink;
  LRelId, LOpArc, LOpCallArc, LChoiceReply, LChoiceArc, LChoiceCallArc, LChoiceRest: String;
  LOpenTok, LOpenCallTok, LCurAnsTok, LCurCallTok: String;
  LReqRelId, LBundleErr, LKeptLabel, LConflictReqRel, LPrefKey, LOrigLower: String;
  LOpenArc, LOpenCallArc: TProductionArcKind;
  LAnsPinned, LCallPinned, LHasPreRestDir, LPreRestReq, LPreRestIsKept: Boolean;
  LReqByOp, LForbidByOp, LPreferByOp, LMuteByOp, LNeedsDensityLift, LExplicitTarget: Boolean;
  LReqExplicitlyTargeted, LHasCallVar, LSavedHardLock, LHasHardLock: Boolean;
  LIsKeptDir, LKeptPrefByChild, LKeptReqByChild, LAllDonorsForbidden, LAnyForbidSet, LReqConflict: Boolean;
  LMatchedAnyCand, LAnyCellMatch, LDupPref, LHasPrefAny: Boolean;
  LBestScoreMilli, LCandScoreMilli: Int64;
  LPreRestRole: String;
  LPreRestSteps, LPreRestWeight, LOpWeight, LCallVarIdx, LPreRestVarIdx: Integer;
  LBridge, LCallBridge: TMusicalBridgeSpec;
  LVars: TGraphVariableSnapshots;
  LBridges: TMusicalBridgeSpecs;
  LBehs: TMusicalBehaviorSpecList;
  LMeasuredAtom, LReboundSpec: TMusicalBehaviorSpec;
  LExtraBundle: TMusicalBehaviorBundle;
  LHasExtraBundle: Boolean;
  LCtx: TBehaviorEvalContext;
  LOpts: TNegotiationOptions;
  LNegRes: TNegotiationResult;
  LDec: TReplyNegotiatedDecision;
  LArcReq: TProductionReplyArcRequest;
  LDeltaMilli: Int64;
  LDir: TRelationshipDirective;

  function SpecHasRequirementNode(const ASpec: TMusicalBehaviorSpec): Boolean;
  var
    NI: Integer;
  begin
    Result := False;
    for NI := 0 to High(ASpec.Nodes) do
      if ASpec.Nodes[NI].Kind = bkRequirement then Exit(True);
  end;
begin
  Result := Default(TReplyNegotiationBundle);
  Result.Status := nsSolved;
  if ADirections.DisableRelationshipBridge or
     (ADirections.Replies = rmThrough) or
     (not APhrase.Solved) or (not AProd.Solved) then
    Exit;
  Result.Enabled := True;

  LHasExtraBundle := False;
  LExtraBundle := Default(TMusicalBehaviorBundle);
  if Trim(ADirections.BehaviorBundleText) <> '' then
  begin
    if not DecodeBehaviorBundleText(ADirections.BehaviorBundleText, LExtraBundle, LBundleErr) then
    begin
      Result.Status := nsInvalidWiring;
      Result.ConflictDetail := 'Invalid saved behavior bundle: ' + LBundleErr;
      Exit;
    end;
    LHasExtraBundle := True;
  end;

  SetLength(LDirMatched, Length(ADirections.RelationshipDirectives));
  SetLength(LCanonOrder, Length(ADirections.RelationshipDirectives));
  SetLength(LCanonKeys, Length(ADirections.RelationshipDirectives));
  for D := 0 to High(LDirMatched) do
  begin
    LDirMatched[D] := False;
    LCanonOrder[D] := D;
    LCanonKeys[D] := CanonicalDirectiveKey(ADirections.RelationshipDirectives[D]);
  end;
  { Canonical deterministic ordering of directives guarantees 100% permutation
    independence regardless of registration or serialization order (Phase B2). }
  for I := 0 to High(LCanonOrder) - 1 do
    for J := I + 1 to High(LCanonOrder) do
      if LCanonKeys[LCanonOrder[J]] < LCanonKeys[LCanonOrder[I]] then
      begin
        LTmpIdx := LCanonOrder[I];
        LCanonOrder[I] := LCanonOrder[J];
        LCanonOrder[J] := LTmpIdx;
      end;

  for P := 0 to High(APhrase.Phrases) do
  begin
    with APhrase.Phrases[P] do
    begin
      LGlobalPhrase := Integer(AFirstBar div 2) + P;
      LGlobalStartBar := Integer(AFirstBar) + StartBar;
      LGlobalEndBar := Integer(AFirstBar) + EndBar;
      LSlot := MotifSlot;
      if PlaysHook or VocalActive or (Density = pcdTacet) or
         not (Role in [prLearnedMotif, prLearnedVar]) or
         (LSlot < 0) or (LSlot > High(AMotifs.Motifs)) then Continue;

      { Evaluate source-backed eligibility on all in-bounds steps of this phrase
        BEFORE bar arc_drop exclusions, so arrangement and reply negotiate together. }
      LFullAllowed := [];
      LLate := [];
      LMaxActive := 16;
      if Density = pcdSparseSing then
        LMaxActive := Round(16 * (100 - BreathPct) / 100);
      for I := 0 to 15 do
      begin
        if AFirstBar * 8 + P * 16 + I >= ATotalCells then Break;
        B := P * 2 + I div 8;
        if B > High(AProd.Bars) then Break;
        Include(LFullAllowed, I);
        if (Density = pcdSparseSing) and (I >= 12) then Include(LLate, I);
      end;

      LElig := QueryMotifReplyEligibility(AMotifs.Motifs[LSlot], LFullAllowed, LLate, LMaxActive);
      LOpenElig := Default(TMotifReplyEligibility);
      if (Density = pcdSparseSing) and (not Pinned) then
        LOpenElig := QueryMotifReplyEligibility(AMotifs.Motifs[LSlot], LFullAllowed, [], 16);

      SetLength(LExRelIds, LElig.ExampleCount);
      SetLength(LExEligible, LElig.ExampleCount);
      SetLength(LExNeedsLift, LElig.ExampleCount);
      SetLength(LExForbidden, LElig.ExampleCount);
      LAvailRelIds := nil;
      for I := 0 to LElig.ExampleCount - 1 do
      begin
        LLink := AMotifs.Motifs[LSlot].Examples[I].ReplyLink;
        LExRelIds[I] := MakeSourceRelationId(mrkCallAnswer,
          AMotifs.Motifs[LSlot].Examples[I].SourceId,
          AMotifs.Motifs[LSlot].Examples[I].SampleRate,
          AMotifs.Motifs[LSlot].Examples[I].FirstFrame,
          AMotifs.Motifs[LSlot].Examples[I].EndFrame,
          LLink.First, LLink.Second, LLink.Span);
        LExEligible[I] := LElig.Examples[I].CanLink;
        LExNeedsLift[I] := False;
        if (not LExEligible[I]) and (Density = pcdSparseSing) and (not Pinned) and
           (I < LOpenElig.ExampleCount) and LElig.Examples[I].BlockedByBudget and
           LOpenElig.Examples[I].CanLink then
        begin
          LExEligible[I] := True;
          LExNeedsLift[I] := True;
        end;
        LExForbidden[I] := False;
        if LExEligible[I] then
        begin
          LIdx := Length(LAvailRelIds);
          SetLength(LAvailRelIds, LIdx + 1);
          LAvailRelIds[LIdx] := LExRelIds[I];
        end;
      end;

      { Phase B1 & B2: Apply FULL role, RelationId, phrase/bar scope, AND exact
        answer-cell eligibility against EACH candidate donor's own ReplyLink
        BEFORE any directive can forbid, require, or contribute preference
        support. Aggregate all eligible preferences once in canonical order. }
      SetLength(LDonorPrefOp, LElig.ExampleCount);
      SetLength(LDonorPrefKept, LElig.ExampleCount);
      SetLength(LDonorPrefTotal, LElig.ExampleCount);
      for I := 0 to LElig.ExampleCount - 1 do
      begin
        LDonorPrefOp[I] := 0;
        LDonorPrefKept[I] := 0;
        LDonorPrefTotal[I] := 0;
      end;
      LSeenPrefKeys := nil;
      LReqRelId := '';
      LConflictReqRel := '';
      LReqConflict := False;
      LReqExplicitlyTargeted := False;
      for DC := 0 to High(LCanonOrder) do
      begin
        D := LCanonOrder[DC];
        LDir := ADirections.RelationshipDirectives[D];
        if LDir.Kind <> rdkAnswerReturn then Continue;
        if not DirectiveMatchesReplyRole(LDir) then Continue;
        if not DirectiveMatchesPhraseScope(LDir, LGlobalStartBar, LGlobalEndBar, LGlobalPhrase) then Continue;
        LOrigLower := LowerCase(Trim(LDir.Origin));
        LIsKeptDir := (LOrigLower = 'kept_discovery');
        { Defense in depth (Phase B3): a blank-ID kept_discovery has no valid
          identity and must NEVER match or lock unrelated material. }
        if LIsKeptDir and (Trim(LDir.RelationId) = '') then Continue;

        LMatchedAnyCand := False;
        LAnyCellMatch := False;
        for I := 0 to LElig.ExampleCount - 1 do
        begin
          if not LExEligible[I] then Continue;
          LCandLink := AMotifs.Motifs[LSlot].Examples[I].ReplyLink;
          if not DirectiveMatchesAnswerCells(LDir, LGlobalPhrase, LCandLink) then Continue;
          LAnyCellMatch := True;
          if (Trim(LDir.RelationId) <> '') and (LExRelIds[I] <> Trim(LDir.RelationId)) then Continue;
          LMatchedAnyCand := True;

          if LDir.Strength = wcsForbid then
            LExForbidden[I] := True
          else if LDir.Strength in [wcsRequire, wcsLock] then
          begin
            if Trim(LDir.RelationId) <> '' then
            begin
              if LReqRelId = '' then
                LReqRelId := Trim(LDir.RelationId)
              else if LReqRelId <> Trim(LDir.RelationId) then
              begin
                LReqConflict := True;
                LConflictReqRel := Trim(LDir.RelationId);
              end;
              if not LIsKeptDir then
                LReqExplicitlyTargeted := True;
            end;
          end
          else if LDir.Strength = wcsPrefer then
          begin
            if Trim(LDir.RelationId) <> '' then
            begin
              LPrefKey := Format('%d|%s|%s|%s|%d', [I, LOrigLower, Trim(LDir.RelationId),
                Trim(LDir.LabelText), Max(1, LDir.Weight)]);
              LDupPref := False;
              for J := 0 to High(LSeenPrefKeys) do
                if LSeenPrefKeys[J] = LPrefKey then begin LDupPref := True; Break; end;
              if not LDupPref then
              begin
                LIdx := Length(LSeenPrefKeys);
                SetLength(LSeenPrefKeys, LIdx + 1);
                LSeenPrefKeys[LIdx] := LPrefKey;
                if LIsKeptDir then
                  Inc(LDonorPrefKept[I], Max(1, LDir.Weight))
                else
                  Inc(LDonorPrefOp[I], Max(1, LDir.Weight));
                LDonorPrefTotal[I] := LDonorPrefOp[I] + LDonorPrefKept[I];
              end;
            end;
          end;
        end;

        { Only an explicit non-kept require for a missing RelationId inside a
          valid in-window target raises an explicit missing-donor contradiction. }
        if (not LMatchedAnyCand) and (not LIsKeptDir) and
           (LDir.Strength in [wcsRequire, wcsLock]) and (Trim(LDir.RelationId) <> '') and
           ((not LDir.HasCellBounds) or LAnyCellMatch) then
        begin
          if (LReqRelId <> '') and (LReqRelId <> Trim(LDir.RelationId)) then
          begin
            LReqConflict := True;
            LConflictReqRel := Trim(LDir.RelationId);
          end;
          LReqRelId := Trim(LDir.RelationId);
          LReqExplicitlyTargeted := True;
        end;
      end;

      { Build exact bitmask of forbidden donor examples for SolveMotifReply }
      LForbidMask := 0;
      LNonForbCount := 0;
      LAnyForbidSet := False;
      for I := 0 to LElig.ExampleCount - 1 do
      begin
        if LExForbidden[I] then
        begin
          LAnyForbidSet := True;
          if I < 32 then
            LForbidMask := LForbidMask or (Cardinal(1) shl I);
        end
        else if LExEligible[I] then
          Inc(LNonForbCount);
      end;
      LAllDonorsForbidden := LAnyForbidSet and (LNonForbCount = 0);

      { Opposing exact donor requirements conflict immediately }
      if LReqConflict then
      begin
        LDec := Default(TReplyNegotiatedDecision);
        LDec.PhraseIndex := P;
        LDec.GlobalPhraseIndex := LGlobalPhrase;
        LDec.MotifSlot := LSlot;
        LDec.ExampleIndex := -1;
        LDec.RequiredExampleIndex := -1;
        LDec.PreferredExampleIndex := -1;
        LDec.ForbiddenExamplesMask := LForbidMask;
        LDec.RelationId := LReqRelId;
        LDec.AvailableDonorRelIds := LAvailRelIds;
        LDec.Status := nsProvenContradiction;
        LDec.RequiredByOperator := True;
        LDec.ConflictDetail := Format(
          'Conflicting required relations "%s" and "%s" on phrase %d',
          [LReqRelId, LConflictReqRel, LGlobalPhrase]);
        SetLength(LDec.ConflictingRules, 2);
        LDec.ConflictingRules[0] := 'op_require_relation:' + LReqRelId;
        LDec.ConflictingRules[1] := 'op_require_relation:' + LConflictReqRel;
        Result.Status := nsProvenContradiction;
        if Result.ConflictDetail = '' then Result.ConflictDetail := LDec.ConflictDetail;
        if Length(Result.ConflictingRules) = 0 then Result.ConflictingRules := LDec.ConflictingRules;
        LIdx := Length(Result.Decisions);
        SetLength(Result.Decisions, LIdx + 1);
        Result.Decisions[LIdx] := LDec;
        Continue;
      end;

      LBestEx := -1;
      LReqEx := -1;
      LPrefEx := -1;
      LNeedsDensityLift := False;

      if LReqRelId <> '' then
      begin
        for I := 0 to LElig.ExampleCount - 1 do
          if LExEligible[I] and (LExRelIds[I] = LReqRelId) then
          begin
            if LExForbidden[I] then
            begin
              { Explicit require + forbid on the SAME donor relation -> hard conflict! }
              LDec := Default(TReplyNegotiatedDecision);
              LDec.PhraseIndex := P;
              LDec.GlobalPhraseIndex := LGlobalPhrase;
              LDec.MotifSlot := LSlot;
              LDec.ExampleIndex := I;
              LDec.RequiredExampleIndex := I;
              LDec.PreferredExampleIndex := -1;
              LDec.ForbiddenExamplesMask := LForbidMask;
              LDec.RelationId := LReqRelId;
              LDec.AvailableDonorRelIds := LAvailRelIds;
              LDec.Status := nsProvenContradiction;
              LDec.RequiredByOperator := True;
              LDec.ConflictDetail := Format(
                'Required relation "%s" is also forbidden on phrase %d',
                [LReqRelId, LGlobalPhrase]);
              SetLength(LDec.ConflictingRules, 2);
              LDec.ConflictingRules[0] := 'op_require_relation:' + LReqRelId;
              LDec.ConflictingRules[1] := 'op_forbid_relation:' + LReqRelId;
              Result.Status := nsProvenContradiction;
              if Result.ConflictDetail = '' then Result.ConflictDetail := LDec.ConflictDetail;
              if Length(Result.ConflictingRules) = 0 then Result.ConflictingRules := LDec.ConflictingRules;
              LIdx := Length(Result.Decisions);
              SetLength(Result.Decisions, LIdx + 1);
              Result.Decisions[LIdx] := LDec;
              LBestEx := -2;
              Break;
            end;
            LBestEx := I;
            LReqEx := I;
            LNeedsDensityLift := LExNeedsLift[I];
            Break;
          end;
        if LBestEx = -2 then Continue;
        if (LBestEx < 0) and LReqExplicitlyTargeted then
        begin
          { Operator explicitly required a specific RelationId on this phrase
            that does not exist or is ineligible in this motif slot! }
          LDec := Default(TReplyNegotiatedDecision);
          LDec.PhraseIndex := P;
          LDec.GlobalPhraseIndex := LGlobalPhrase;
          LDec.MotifSlot := LSlot;
          LDec.ExampleIndex := -1;
          LDec.RequiredExampleIndex := -1;
          LDec.PreferredExampleIndex := -1;
          LDec.ForbiddenExamplesMask := LForbidMask;
          LDec.RelationId := LReqRelId;
          LDec.AvailableDonorRelIds := LAvailRelIds;
          LDec.Status := nsProvenContradiction;
          LDec.RequiredByOperator := True;
          LDec.ConflictDetail := Format(
            'Required relation "%s" is missing or ineligible in phrase %d (slot %d)',
            [LReqRelId, LGlobalPhrase, LSlot]);
          SetLength(LDec.ConflictingRules, 1);
          LDec.ConflictingRules[0] := 'op_require_relation:' + LReqRelId;
          Result.Status := nsProvenContradiction;
          if Result.ConflictDetail = '' then
            Result.ConflictDetail := LDec.ConflictDetail;
          if Length(Result.ConflictingRules) = 0 then
            Result.ConflictingRules := LDec.ConflictingRules;
          LIdx := Length(Result.Decisions);
          SetLength(Result.Decisions, LIdx + 1);
          Result.Decisions[LIdx] := LDec;
          Continue;
        end;
      end;

      LHasPrefAny := False;
      LBestPrefW := 0;
      LBestScoreMilli := -1;
      for I := 0 to LElig.ExampleCount - 1 do
        if LExEligible[I] and (not LExForbidden[I]) and (LDonorPrefTotal[I] > 0) then
        begin
          LHasPrefAny := True;
          LCandScoreMilli := 1000 +
            Int64(AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000) * 2 +
            Int64(LDonorPrefOp[I]) * 500 + Int64(LDonorPrefKept[I]) * 400;
          if (LPrefEx < 0) or (LCandScoreMilli > LBestScoreMilli) or
             ((LCandScoreMilli = LBestScoreMilli) and (LDonorPrefTotal[I] > LBestPrefW)) then
          begin
            LBestScoreMilli := LCandScoreMilli;
            LBestPrefW := LDonorPrefTotal[I];
            LPrefEx := I;
          end;
        end;

      if (LBestEx < 0) and LHasPrefAny and (LPrefEx >= 0) then
      begin
        LBestEx := LPrefEx;
        LNeedsDensityLift := LExNeedsLift[LPrefEx];
      end;

      if LBestEx < 0 then
      begin
        LBestSim := -1;
        { First check directly eligible (non-lifted) non-forbidden donors }
        for I := 0 to LElig.ExampleCount - 1 do
          if LExEligible[I] and (not LExNeedsLift[I]) and (not LExForbidden[I]) and
             (AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000 > LBestSim) then
          begin
            LBestSim := AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000;
            LBestEx := I;
            LNeedsDensityLift := False;
          end;
        { Next check density-lifted unlocked sparse_sing donors }
        if LBestEx < 0 then
          for I := 0 to LElig.ExampleCount - 1 do
            if LExEligible[I] and LExNeedsLift[I] and (not LExForbidden[I]) and
               (AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000 > LBestSim) then
            begin
              LBestSim := AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000;
              LBestEx := I;
              LNeedsDensityLift := True;
            end;
        { If every donor was forbidden by an exact RelationId forbid, still pick
          the forbidden donor so negotiation records the explicit forbid cleanly }
        if LBestEx < 0 then
          for I := 0 to LElig.ExampleCount - 1 do
            if LExEligible[I] and
               (AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000 > LBestSim) then
            begin
              LBestSim := AMotifs.Motifs[LSlot].Examples[I].ReplyLink.Similarity1000;
              LBestEx := I;
              LNeedsDensityLift := LExNeedsLift[I];
            end;
      end;
      if LBestEx < 0 then Continue;

      LLink := AMotifs.Motifs[LSlot].Examples[LBestEx].ReplyLink;
      LRelId := LExRelIds[LBestEx];

      LCallBar := P * 2 + (LLink.First div 8);
      LAnsBar := P * 2 + (LLink.Second div 8);
      if (LCallBar < 0) or (LCallBar > High(AProd.Bars)) or
         (LAnsBar < 0) or (LAnsBar > High(AProd.Bars)) then Continue;
      LGlobalCallBar := Integer(AFirstBar) + LCallBar;
      LGlobalAnsBar := Integer(AFirstBar) + LAnsBar;

      { Check operator directives and saved child discoveries separately so a
        kept child discovery casts ONE roChildDiscovery vote (never doubling as
        an operator preference!) and obeys strict RelationId/scope/source matching. }
      LReqByOp := False;
      LForbidByOp := LAllDonorsForbidden;
      LPreferByOp := False;
      LMuteByOp := False;
      LExplicitTarget := False;
      LOpWeight := 0;
      LKeptPrefByChild := False;
      LKeptReqByChild := False;
      LKeptWeight := 0;
      LKeptLabel := 'Kept child discovery';
      LHasPreRestDir := False;
      LPreRestReq := False;
      LPreRestIsKept := False;
      LPreRestRole := '';
      LPreRestSteps := 1;
      LPreRestWeight := 4;
      for DC := 0 to High(LCanonOrder) do
      begin
        D := LCanonOrder[DC];
        LDir := ADirections.RelationshipDirectives[D];
        LOrigLower := LowerCase(Trim(LDir.Origin));
        LIsKeptDir := (LOrigLower = 'kept_discovery');
        if (LDir.Kind = rdkAnswerReturn) and (not DirectiveMatchesReplyRole(LDir)) then
          Continue;
        if LIsKeptDir and (Trim(LDir.RelationId) = '') then
          Continue;
        if not DirectiveMatchesPhraseScope(LDir, LGlobalStartBar, LGlobalEndBar, LGlobalPhrase) then
          Continue;
        if not DirectiveMatchesAnswerCells(LDir, LGlobalPhrase, LLink) then
          Continue;
        { An exact-donor forbid or competing exact-donor preference whose own
          candidate answer cells fell inside caller scope still explicitly
          targets this phrase even though LBestEx resolved to a higher-ranked legal donor. }
        if (not LIsKeptDir) and (LDir.Kind = rdkAnswerReturn) and
           (LDir.Strength in [wcsForbid, wcsPrefer]) and
           (Trim(LDir.RelationId) <> '') and (Trim(LDir.RelationId) <> LRelId) then
        begin
          for I := 0 to LElig.ExampleCount - 1 do
            if LExEligible[I] and (LExRelIds[I] = Trim(LDir.RelationId)) and
               DirectiveMatchesAnswerCells(LDir, LGlobalPhrase, AMotifs.Motifs[LSlot].Examples[I].ReplyLink) then
            begin
              LDirMatched[D] := True;
              LExplicitTarget := True;
              Break;
            end;
          Continue;
        end;
        if (Trim(LDir.RelationId) <> '') and (Trim(LDir.RelationId) <> LRelId) then
          Continue;
        LDirMatched[D] := True;
        if LDir.Kind = rdkAnswerReturn then
        begin
          if LIsKeptDir then
          begin
            if Trim(LDir.LabelText) <> '' then LKeptLabel := Trim(LDir.LabelText);
            case LDir.Strength of
              wcsRequire, wcsLock:
                begin
                  LKeptReqByChild := True;
                  if Trim(LDir.RelationId) <> '' then LReqEx := LBestEx;
                end;
              wcsPrefer:
                begin
                  LKeptPrefByChild := True;
                  LKeptWeight := Max(LKeptWeight, Max(1, LDir.Weight));
                  if LDonorPrefKept[LBestEx] > 0 then
                    LKeptWeight := LDonorPrefKept[LBestEx];
                end;
            end;
          end
          else
          begin
            LExplicitTarget := True;
            case LDir.Strength of
              wcsRequire, wcsLock:
                begin
                  LReqByOp := True;
                  if Trim(LDir.RelationId) <> '' then LReqEx := LBestEx;
                end;
              wcsForbid:
                LForbidByOp := True;
              wcsMute:
                LMuteByOp := True;
              wcsPrefer:
                begin
                  LPreferByOp := True;
                  LOpWeight := Max(LOpWeight, Max(1, LDir.Weight));
                  if LDonorPrefOp[LBestEx] > 0 then
                    LOpWeight := LDonorPrefOp[LBestEx];
                end;
            end;
          end;
        end
        else if LDir.Kind = rdkRestBeforeAnswer then
        begin
          LHasPreRestDir := True;
          if LIsKeptDir then
            LPreRestIsKept := True;
          if LDir.RoleName <> '' then LPreRestRole := LDir.RoleName else LPreRestRole := 'harmony';
          LPreRestSteps := Max(1, Min(4, LDir.PreAnswerRestSteps));
          if LDir.Strength in [wcsRequire, wcsLock] then
            LPreRestReq := True
          else
            LPreRestWeight := Max(1, LDir.Weight);
        end;
      end;

      { Resolve global operator pins on BOTH AnswerBar AND CallBar }
      LAnsPinned := HasOperatorBarArcPin(AOperatorPins, LGlobalAnsBar, LOpArc) or
                    (AProd.Bars[LAnsBar].Pinned and (AProd.Bars[LAnsBar].Arc = pakDrop));
      if not HasOperatorBarArcPin(AOperatorPins, LGlobalAnsBar, LOpArc) then
        LOpArc := ProductionArcToken(AProd.Bars[LAnsBar].Arc);

      LCallPinned := HasOperatorBarArcPin(AOperatorPins, LGlobalCallBar, LOpCallArc) or
                     (AProd.Bars[LCallBar].Pinned and (AProd.Bars[LCallBar].Arc = pakDrop));
      if not HasOperatorBarArcPin(AOperatorPins, LGlobalCallBar, LOpCallArc) then
        LOpCallArc := ProductionArcToken(AProd.Bars[LCallBar].Arc);

      if LCallBar = LAnsBar then
        LAnsPinned := LAnsPinned or LCallPinned;

      LOpenArc := PickOpenArcForBar(AProd, ALearnedProd, LCallBar, LAnsBar);
      LOpenTok := ProductionArcToken(LOpenArc);
      LCurAnsTok := ProductionArcToken(AProd.Bars[LAnsBar].Arc);

      LOpenCallArc := PickOpenArcForBar(AProd, ALearnedProd, LAnsBar, LCallBar);
      LOpenCallTok := ProductionArcToken(LOpenCallArc);
      LCurCallTok := ProductionArcToken(AProd.Bars[LCallBar].Arc);

      { Build first-class Stage R2 Visible Bridges:
        1) AnswerBar bridge: Phrase Return <-> Arrangement Answer Bar Arc
        2) CallBar bridge (when CallBar <> AnswerBar): Phrase Return <-> Call Bar Arc }
      LBridge := MakeBridgeSpec(
        Format('br_reply_p%d_b%d', [LGlobalPhrase, LGlobalAnsBar]),
        Format('Lead Call->Answer (p%d) <-> Bar %d Arc', [LGlobalPhrase, LGlobalAnsBar]),
        mgpPhrase, mepReturnWindow, 'lead',
        mgpArrangement, mepArcOptions, 'arrangement',
        roMeasuredSource, True);
      AddBridgePairRule(LBridge, 'rule_no_linked_on_drop', 'linked', 'arc_drop', False,
        Format('arc_drop on bar %d excludes steps needed for the linked answer', [LGlobalAnsBar]),
        roMeasuredSource);

      LHasCallVar := (LCallBar <> LAnsBar);
      if LHasCallVar then
      begin
        LCallBridge := MakeBridgeSpec(
          Format('br_reply_call_p%d_b%d', [LGlobalPhrase, LGlobalCallBar]),
          Format('Lead Call->Answer (p%d) <-> Call Bar %d Arc', [LGlobalPhrase, LGlobalCallBar]),
          mgpPhrase, mepReturnWindow, 'lead',
          mgpArrangement, mepArcOptions, 'arrangement_call',
          roMeasuredSource, True);
        AddBridgePairRule(LCallBridge, 'rule_no_linked_on_call_drop', 'linked', 'arc_drop', False,
          Format('arc_drop on call bar %d excludes steps needed for the call motif', [LGlobalCallBar]),
          roMeasuredSource);
        SetLength(LBridges, 2);
        LBridges[0] := LBridge;
        LBridges[1] := LCallBridge;
      end
      else
      begin
        SetLength(LBridges, 1);
        LBridges[0] := LBridge;
      end;

      { Variables: reply_choice, answer_bar_arc, optional call_bar_arc, optional pre_answer_rest }
      LCallVarIdx := -1;
      LPreRestVarIdx := -1;
      LIdx := 2;
      if LHasCallVar then begin LCallVarIdx := LIdx; Inc(LIdx); end;
      if LHasPreRestDir then begin LPreRestVarIdx := LIdx; Inc(LIdx); end;
      SetLength(LVars, LIdx);

      LVars[0] := MakeVariableSnapshot(
        Format('phr_%d_reply', [LGlobalPhrase]), mgpPhrase, mepReturnWindow, 'lead',
        [MakeCandidateSpec('linked', 4000), MakeCandidateSpec('through', 4000)]);

      if LCurAnsTok = 'arc_drop' then
        LVars[1] := MakeVariableSnapshot(
          Format('bar_%d_arc', [LGlobalAnsBar]),
          mgpArrangement, mepArcOptions, 'arrangement',
          [MakeCandidateSpec('arc_drop', 4500), MakeCandidateSpec(LOpenTok, 4000)],
          LAnsPinned, LOpArc)
      else
        LVars[1] := MakeVariableSnapshot(
          Format('bar_%d_arc', [LGlobalAnsBar]),
          mgpArrangement, mepArcOptions, 'arrangement',
          [MakeCandidateSpec(LCurAnsTok, 4500), MakeCandidateSpec('arc_drop', 3500)],
          LAnsPinned, LOpArc);

      if LHasCallVar then
      begin
        if LCurCallTok = 'arc_drop' then
          LVars[LCallVarIdx] := MakeVariableSnapshot(
            Format('bar_%d_call_arc', [LGlobalCallBar]),
            mgpArrangement, mepArcOptions, 'arrangement_call',
            [MakeCandidateSpec('arc_drop', 4500), MakeCandidateSpec(LOpenCallTok, 4000)],
            LCallPinned, LOpCallArc)
        else
          LVars[LCallVarIdx] := MakeVariableSnapshot(
            Format('bar_%d_call_arc', [LGlobalCallBar]),
            mgpArrangement, mepArcOptions, 'arrangement_call',
            [MakeCandidateSpec(LCurCallTok, 4500), MakeCandidateSpec('arc_drop', 3500)],
            LCallPinned, LOpCallArc);
      end;

      if LHasPreRestDir then
        LVars[LPreRestVarIdx] := MakeVariableSnapshot(
          Format('phr_%d_pre_rest_%s', [LGlobalPhrase, LPreRestRole]),
          mgpHarmony, mepSpaceInput, LPreRestRole,
          [MakeCandidateSpec('rest', 4000), MakeCandidateSpec('play', 4500)]);

      { Composable behaviors: measured source similarity + operator preferences/locks + saved child bundle }
      LBehs := nil;
      if LLink.Similarity1000 > 0 then
      begin
        { Measured source similarity 1..1000 -> 1000..3000 milli-units (purely measured!) }
        LDeltaMilli := Max(1000, Min(3000, 1000 + Int64(LLink.Similarity1000) * 2));
        LMeasuredAtom := BehaviorAtom(
          Format('measured_reply_p%d', [LGlobalPhrase]),
          Format('Measured call->answer similarity %d/1000', [LLink.Similarity1000]),
          mgpPhrase, mepReturnWindow, 'lead', 'linked',
          LDeltaMilli, LRelId, roMeasuredSource,
          Format('%d..%d', [AMotifs.Motifs[LSlot].Examples[LBestEx].FirstFrame,
                            AMotifs.Motifs[LSlot].Examples[LBestEx].EndFrame]),
          LBridge.BridgeId,
          True, mgpArrangement, mepArcOptions, 'arrangement', LOpenTok);
        if LMuteByOp then
          LMeasuredAtom := BehaviorMuted(
            Format('muted_measured_reply_p%d', [LGlobalPhrase]), LMeasuredAtom, False);
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := LMeasuredAtom;
      end;

      if LPreferByOp and (not LMuteByOp) then
      begin
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := BehaviorAtom(
          Format('op_prefer_answer_p%d', [LGlobalPhrase]),
          'Operator preference for linked answer',
          mgpPhrase, mepReturnWindow, 'lead', 'linked',
          Int64(LOpWeight) * 500, 'op_pref:' + LRelId, roOperatorDirection,
          '', LBridge.BridgeId,
          True, mgpArrangement, mepArcOptions, 'arrangement', LOpenTok);
      end;

      if LReqByOp then
      begin
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := BehaviorRequirement(
          Format('op_require_answer_p%d', [LGlobalPhrase]),
          'Operator requires linked answer',
          rkRequireCandidate, mgpPhrase, mepReturnWindow, 'lead', 'linked',
          Format('Operator required answer on phrase %d (%s)', [LGlobalPhrase, LRelId]),
          roOperatorDirection, LBridge.BridgeId);
      end;

      if LForbidByOp then
      begin
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := BehaviorRequirement(
          Format('op_forbid_answer_p%d', [LGlobalPhrase]),
          'Operator forbids linked answer',
          rkForbidCandidate, mgpPhrase, mepReturnWindow, 'lead', 'linked',
          Format('Operator forbade answer on phrase %d', [LGlobalPhrase]),
          roOperatorDirection, LBridge.BridgeId);
      end;

      if LHasPreRestDir then
      begin
        SetLength(LBehs, Length(LBehs) + 1);
        if LPreRestIsKept then
        begin
          if LPreRestReq then
            LBehs[High(LBehs)] := BehaviorRequirement(
              Format('kept_cond_rest_p%d', [LGlobalPhrase]),
              'Kept conditional rest before linked answer',
              rkConditionalRequireCandidate, mgpHarmony, mepSpaceInput, LPreRestRole, 'rest',
              Format('Kept %s rest %d step(s) before linked answer', [LPreRestRole, LPreRestSteps]),
              roChildDiscovery, '',
              True, mgpPhrase, mepReturnWindow, 'lead', 'linked')
          else
            LBehs[High(LBehs)] := BehaviorAtom(
              Format('kept_pref_rest_p%d', [LGlobalPhrase]),
              'Kept preference for rest before linked answer',
              mgpHarmony, mepSpaceInput, LPreRestRole, 'rest',
              Int64(LPreRestWeight) * 400, 'kept_rest:' + LRelId, roChildDiscovery, '', '',
              True, mgpPhrase, mepReturnWindow, 'lead', 'linked');
        end
        else
        begin
          if LPreRestReq then
            LBehs[High(LBehs)] := BehaviorRequirement(
              Format('op_cond_rest_p%d', [LGlobalPhrase]),
              'Conditional rest before linked answer',
              rkConditionalRequireCandidate, mgpHarmony, mepSpaceInput, LPreRestRole, 'rest',
              Format('Require %s rest %d step(s) before linked answer', [LPreRestRole, LPreRestSteps]),
              roOperatorDirection, '',
              True, mgpPhrase, mepReturnWindow, 'lead', 'linked')
          else
            LBehs[High(LBehs)] := BehaviorAtom(
              Format('op_pref_rest_p%d', [LGlobalPhrase]),
              'Prefer rest before linked answer',
              mgpHarmony, mepSpaceInput, LPreRestRole, 'rest',
              Int64(LPreRestWeight) * 500, 'op_rest:' + LRelId, roOperatorDirection, '', '',
              True, mgpPhrase, mepReturnWindow, 'lead', 'linked');
        end;
      end;

      if LKeptPrefByChild then
      begin
        LReboundSpec := BehaviorAtom(
          Format('kept_discovery_p%d', [LGlobalPhrase]),
          LKeptLabel,
          mgpPhrase, mepReturnWindow, 'lead', 'linked',
          Int64(LKeptWeight) * 400, 'kept:' + LRelId, roChildDiscovery,
          '', LBridge.BridgeId,
          True, mgpArrangement, mepArcOptions, 'arrangement', LOpenTok);
        if LMuteByOp then
          LReboundSpec := BehaviorMuted(
            Format('muted_kept_discovery_p%d', [LGlobalPhrase]), LReboundSpec, False);
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := LReboundSpec;
      end;

      if LKeptReqByChild then
      begin
        SetLength(LBehs, Length(LBehs) + 1);
        LBehs[High(LBehs)] := BehaviorRequirement(
          Format('kept_lock_p%d', [LGlobalPhrase]),
          LKeptLabel,
          rkRequireCandidate, mgpPhrase, mepReturnWindow, 'lead', 'linked',
          Format('Kept child discovery lock on phrase %d (%s)', [LGlobalPhrase, LRelId]),
          roChildDiscovery, LBridge.BridgeId);
      end;

      LCtx := Default(TBehaviorEvalContext);
      LCtx.BarIndex := LGlobalAnsBar;
      LCtx.PhraseIndex := LGlobalPhrase;
      LCtx.SectionName := SectionToken;
      LCtx.RelationId := LRelId;
      LCtx.RoleName := 'lead';

      { Merge saved child-style behaviors (if present and matching scope/role/relation).
        Soft mute must NEVER disable saved hard locks (bkRequirement). }
      LSavedHardLock := False;
      if LHasExtraBundle then
        for I := 0 to High(LExtraBundle.Behaviors) do
          if RebindSavedBehaviorForReply(LExtraBundle.Behaviors[I], LBridge.BridgeId,
               LCtx, LHasPreRestDir, LPreRestRole, LReboundSpec) then
          begin
            if SpecHasRequirementNode(LReboundSpec) then
              LSavedHardLock := True
            else if LMuteByOp then
              LReboundSpec := BehaviorMuted('muted_saved_' + IntToStr(I), LReboundSpec, False);
            SetLength(LBehs, Length(LBehs) + 1);
            LBehs[High(LBehs)] := LReboundSpec;
          end;
      LHasHardLock := LReqByOp or LKeptReqByChild or LSavedHardLock;

      LOpts := DefaultNegotiationOptions(ASeed xor Cardinal((LGlobalPhrase + 1) * 7919), AMaxSearchSteps);
      LNegRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, LOpts);

      LDec := Default(TReplyNegotiatedDecision);
      LDec.PhraseIndex := P;
      LDec.GlobalPhraseIndex := LGlobalPhrase;
      LDec.MotifSlot := LSlot;
      LDec.ExampleIndex := LBestEx;
      LDec.RequiredExampleIndex := LReqEx;
      LDec.PreferredExampleIndex := LPrefEx;
      LDec.DonorPreferenceWeights := Copy(LDonorPrefTotal);
      LDec.ForbiddenExamplesMask := LForbidMask;
      LDec.CallBar := LCallBar;
      LDec.AnswerBar := LAnsBar;
      LDec.GlobalCallBar := LGlobalCallBar;
      LDec.GlobalAnswerBar := LGlobalAnsBar;
      LDec.RelationId := LRelId;
      LDec.AvailableDonorRelIds := LAvailRelIds;
      LDec.Link := LLink;
      LDec.Status := LNegRes.Status;
      LDec.BridgeMuted := LMuteByOp;
      LDec.RequiredByOperator := LReqByOp;
      LDec.ExplicitlyTargetedByOperator := LExplicitTarget;
      LDec.ConflictDetail := LNegRes.ConflictDetail;
      LDec.ConflictingRules := LNegRes.ConflictingRuleIds;
      LDec.Bridge := LBridge;
      LDec.RestBeforeAnswerRole := LPreRestRole;
      LDec.RestBeforeAnswerSteps := LPreRestSteps;
      LDec.RestBeforeAnswerRequired := LPreRestReq;

      if LNegRes.Status = nsSolved then
      begin
        FindNegotiatedChoice(LNegRes, LVars[0].VariableId, LChoiceReply);
        FindNegotiatedChoice(LNegRes, LVars[1].VariableId, LChoiceArc);
        FindNegotiatedTrace(LNegRes, LVars[0].VariableId, LDec.Trace);
        if not TryParseProductionArcToken(LChoiceArc, LDec.ChosenArc) then
          LDec.ChosenArc := AProd.Bars[LAnsBar].Arc;
        if LHasCallVar and FindNegotiatedChoice(LNegRes, LVars[LCallVarIdx].VariableId, LChoiceCallArc) then
        begin
          if not TryParseProductionArcToken(LChoiceCallArc, LDec.ChosenCallArc) then
            LDec.ChosenCallArc := AProd.Bars[LCallBar].Arc;
        end
        else
          LDec.ChosenCallArc := AProd.Bars[LCallBar].Arc;

        if LMuteByOp and (not LHasHardLock) then
        begin
          LDec.ReplyIntent := mriMuteBridge;
          LDec.RestBeforeAnswerActive := False;
        end
        else if LChoiceReply = 'linked' then
        begin
          if LHasHardLock then LDec.ReplyIntent := mriRequireLinked
          else LDec.ReplyIntent := mriPreferLinked;
          LDec.ReconsiderDensity := LNeedsDensityLift;

          { Protect or open the call bar if unlocked so downstream production
            refinement (e.g. breath fills / climax lifts) never collapses it to arc_drop. }
          if (not LCallPinned) and (LCallBar <> LAnsBar) and (LDec.ChosenCallArc <> pakDrop) then
          begin
            LDec.OpenedCallBar := (AProd.Bars[LCallBar].Arc = pakDrop);
            LArcReq := Default(TProductionReplyArcRequest);
            LArcReq.BarIndex := LCallBar;
            LArcReq.PhraseIndex := P;
            LArcReq.PreferredArc := LDec.ChosenCallArc;
            SetLength(LArcReq.AllowedArcs, 3);
            LArcReq.AllowedArcs[0] := LArcReq.PreferredArc;
            LArcReq.AllowedArcs[1] := pakPulse;
            LArcReq.AllowedArcs[2] := pakLift;
            LArcReq.Required := LReqByOp;
            LArcReq.RelationId := LRelId;
            LArcReq.Reason := Format('Keep unlocked bar %d open for call->answer motif call', [LGlobalCallBar]);
            LReqIdx := Length(Result.ArcRequests);
            SetLength(Result.ArcRequests, LReqIdx + 1);
            Result.ArcRequests[LReqIdx] := LArcReq;
          end;

          { Protect or open the answer bar if unlocked so downstream production
            refinement honors the negotiated Phrase <-> Arrangement bridge. }
          if (not LAnsPinned) and (LDec.ChosenArc <> pakDrop) then
          begin
            LDec.OpenedAnswerBar := (AProd.Bars[LAnsBar].Arc = pakDrop);
            LArcReq := Default(TProductionReplyArcRequest);
            LArcReq.BarIndex := LAnsBar;
            LArcReq.PhraseIndex := P;
            LArcReq.PreferredArc := LDec.ChosenArc;
            SetLength(LArcReq.AllowedArcs, 3);
            LArcReq.AllowedArcs[0] := LDec.ChosenArc;
            LArcReq.AllowedArcs[1] := pakPulse;
            LArcReq.AllowedArcs[2] := pakLift;
            LArcReq.Required := LReqByOp;
            LArcReq.RelationId := LRelId;
            LArcReq.Reason := Format('Keep unlocked bar %d open for linked answer (%s)', [LGlobalAnsBar, LRelId]);
            LReqIdx := Length(Result.ArcRequests);
            SetLength(Result.ArcRequests, LReqIdx + 1);
            Result.ArcRequests[LReqIdx] := LArcReq;
          end;

          if LHasPreRestDir and FindNegotiatedChoice(LNegRes, LVars[LPreRestVarIdx].VariableId, LChoiceRest) then
            LDec.RestBeforeAnswerActive := (LChoiceRest = 'rest');
        end
        else
        begin
          if LForbidByOp then LDec.ReplyIntent := mriForbidLinked
          else LDec.ReplyIntent := mriAuto;
          LDec.YieldedToPin :=
            (LAnsPinned and (LOpArc = 'arc_drop')) or
            (LCallPinned and (LOpCallArc = 'arc_drop'));
          LDec.RestBeforeAnswerActive := False;
        end;
      end
      else
      begin
        { Honest failure propagation: record exact conflict or budget exhaustion }
        Result.Status := LNegRes.Status;
        if Result.ConflictDetail = '' then
          Result.ConflictDetail := LNegRes.Detail;
        if Length(LNegRes.ConflictingRuleIds) > 0 then
          Result.ConflictingRules := LNegRes.ConflictingRuleIds;
      end;

      LIdx := Length(Result.Decisions);
      SetLength(Result.Decisions, LIdx + 1);
      Result.Decisions[LIdx] := LDec;

      LIdx := Length(Result.Bridges);
      SetLength(Result.Bridges, LIdx + 1);
      Result.Bridges[LIdx] := LBridge;
    end;
  end;

  { Hard failure check: an explicit operator require/lock directive targeting this
    chapter (or naming a specific RelationId) MUST NOT vanish silently when zero
    phrases/donors matched it! }
  if Result.Status = nsSolved then
    for D := 0 to High(ADirections.RelationshipDirectives) do
    begin
      LDir := ADirections.RelationshipDirectives[D];
      if (LDir.Kind = rdkAnswerReturn) and (LDir.Strength in [wcsRequire, wcsLock]) and
         (LowerCase(Trim(LDir.Origin)) <> 'kept_discovery') and
         (not LDirMatched[D]) and
         DirectiveTargetsChapter(LDir, AFirstBar, Length(AProd.Bars), Length(APhrase.Phrases), ATotalCells) then
      begin
        Result.Status := nsProvenContradiction;
        if LDir.RelationId <> '' then
          Result.ConflictDetail := Format(
            'Required relation "%s" matched no eligible motif donor in chapter bars %d..%d',
            [LDir.RelationId, Integer(AFirstBar), Integer(AFirstBar) + High(AProd.Bars)])
        else
          Result.ConflictDetail := Format(
            'Required answer directive (phrase=%d, bars=%d..%d) matched no eligible phrase in chapter bars %d..%d',
            [LDir.PhraseIndex, LDir.StartBar, LDir.EndBar,
             Integer(AFirstBar), Integer(AFirstBar) + High(AProd.Bars)]);
        SetLength(Result.ConflictingRules, 1);
        Result.ConflictingRules[0] := 'op_unmatched_require:' + LDir.RelationId;
        Break;
      end;
    end;
end;

function FindNegotiatedReplyForPhrase(const ABundle: TReplyNegotiationBundle;
  const APhraseIndex: Integer; out ADec: TReplyNegotiatedDecision): Boolean;
var
  I: Integer;
begin
  ADec := Default(TReplyNegotiatedDecision);
  for I := 0 to High(ABundle.Decisions) do
    if ABundle.Decisions[I].PhraseIndex = APhraseIndex then
    begin
      ADec := ABundle.Decisions[I];
      Exit(True);
    end;
  Result := False;
end;

end.
