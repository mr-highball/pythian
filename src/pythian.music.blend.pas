(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.blend;

{$mode delphi}{$H+}

interface

const
  MaximumMusicBlendWeight = 64;

type
  { musical contributions and selected rules/sounds are separate.
    Parents are explicit indices 0 and 1; zero weight excludes observations,
    never implicitly replaces a rule or instrument. This contract owns no model. }
  TMusicBlendProvider = record
    LeftWeight: Integer;
    RightWeight: Integer;
    ControlParent: Integer;
  end;
  TMusicBlendPart = record
    InstrumentParent: Integer;
    EffectsParent: Integer;
    ExpressionParent: Integer;
  end;
  TMusicBlendContext = (mbcKeepBase, mbcDrivenRole, mbcAllRoles);
  TMusicBlendTempo = (mbtBase, mbtWeighted, mbtLeft, mbtRight);
  { Separate musical dimensions for child-style inheritance and reblend.
    Portable native + pas2js, WFC-free. }
  TMusicBlendDimension = (
    mbdHarmony,
    mbdRhythm,
    mbdMelody,
    mbdExpression,
    mbdForm,
    mbdSound,
    mbdInstruments
  );
  TMusicBlendRelationshipMode = (mbrmPreference, mbrmLock);
  TMusicBlendContributionRole = (
    mbcrLeftOnly,
    mbcrLeftIdentityRightEnrich,
    mbcrSharedIdentity,
    mbcrRightIdentityLeftEnrich,
    mbcrRightOnly
  );
  TMusicBlendDimensionControl = record
    IdentityPercent: Integer;    // 0 = Parent A owns identity, 50 = shared, 100 = Parent B owns identity
    EnrichmentPercent: Integer;  // 0 = no vocabulary widening from secondary parent, 100 = full widening
    LockMode: TMusicBlendRelationshipMode;
    LockedParent: Integer;       // -1 = infer from IdentityPercent, 0 = Parent A, 1 = Parent B
  end;
  TMusicBlendDimensions = array[TMusicBlendDimension] of TMusicBlendDimensionControl;

  { Explicit parent relationship rule carried across a child blend/reblend.
    Soft preferences bias WFC while preserving alternatives; hard locks narrow
    the legal domain and surface explicit conflicts when mutually incompatible. }
  TMusicBlendRelationshipConstraint = record
    Dimension: TMusicBlendDimension;
    ProviderIndex: Integer;      // -1 = all providers mapped to Dimension, or 0..8
    ParentSide: Integer;         // 0 = Parent A, 1 = Parent B
    Mode: TMusicBlendRelationshipMode;
    LabelText: String;
    Origin: String;              // 'learned_parent' | 'operator' | 'mcp' | 'inherited'
    AllowedTokens: array of String;
    MinPitch: Integer;           // -1 = unbounded
    MaxPitch: Integer;           // -1 = unbounded
  end;
  TMusicBlendRelationshipConstraints = array of TMusicBlendRelationshipConstraint;

  TMusicBlendDimensionProvenance = record
    Dimension: TMusicBlendDimension;
    IdentityPercent: Integer;
    EnrichmentPercent: Integer;
    DonorOnlyScale01: Double;
    LeftWeight: Integer;
    RightWeight: Integer;
    PrimaryParent: Integer;      // 0 = A, 1 = B, -1 = shared
    EnrichmentParent: Integer;   // -1 = none, 0 = A, 1 = B, 2 = both
    Role: TMusicBlendContributionRole;
    LockMode: TMusicBlendRelationshipMode;
    LockedParent: Integer;
    VocabularyWidened: Boolean;
    LeftTokenCount: Integer;
    RightTokenCount: Integer;
    ChildTokenCount: Integer;
    WidenedTokenCount: Integer;
  end;
  TMusicBlendDimensionProvenances = array[TMusicBlendDimension] of TMusicBlendDimensionProvenance;

  TMusicBlendConflict = record
    IsHardConflict: Boolean;     // False = soft uncertainty/exception, True = contradictory hard locks
    Dimension: TMusicBlendDimension;
    ProviderKey: String;
    LeftLabel: String;
    RightLabel: String;
    Reason: String;
    SuggestedRelaxation: String;
  end;
  TMusicBlendConflicts = array of TMusicBlendConflict;

  TMusicBlendPlan = record
    Providers: array of TMusicBlendProvider;
    Parts: array of TMusicBlendPart;
    BaseParent: Integer;
    TempoMode: TMusicBlendTempo;
    MasterParent: Integer;
    FormParent: Integer;
    UnionPitchRanges: Boolean;
    Context: TMusicBlendContext;
    HasDimensions: Boolean;
    Dimensions: TMusicBlendDimensions;
    Constraints: TMusicBlendRelationshipConstraints;
  end;

function MusicBlendDimensionName(const ADim: TMusicBlendDimension): String;
function TryParseMusicBlendDimension(const AName: String; out ADim: TMusicBlendDimension): Boolean;
function MusicBlendContributionRoleName(const ARole: TMusicBlendContributionRole): String;
function MusicBlendRelationshipModeName(const AMode: TMusicBlendRelationshipMode): String;
function DefaultMusicBlendDimensions(const AIdentityPercent: Integer = 50;
  const AEnrichmentPercent: Integer = 50): TMusicBlendDimensions;
{ Computes bounded whole-number (LeftWeight, RightWeight) and contribution role
  separating IdentityPercent (who steers character) from EnrichmentPercent
  (whether the secondary parent widens available WFC choices). }
procedure MusicBlendIdentityEnrichmentWeights(const AIdentityPercent, AEnrichmentPercent: Integer;
  out ALeft, ARight: Integer; out ARole: TMusicBlendContributionRole);
{ Single authoritative resolver for dimensional weights, role and independent
  donor-only vocabulary scaling (honoring explicit lock mode consistently across
  WFC providers, provenance summaries, and learned style-graph blends). }
procedure ResolveMusicBlendDimensionWeights(const ACtrl: TMusicBlendDimensionControl;
  out ALeft, ARight: Integer; out ARole: TMusicBlendContributionRole;
  out ADonorOnlyScale01: Double);
{ Builds a canonical 9-provider / 6-part TMusicBlendPlan from separate
  per-dimension identity & enrichment controls and optional relationship rules. }
function BuildMusicBlendPlanFromDimensions(const ADimensions: TMusicBlendDimensions;
  const ATempoMode: TMusicBlendTempo = mbtWeighted;
  const AContext: TMusicBlendContext = mbcKeepBase;
  const AConstraints: TMusicBlendRelationshipConstraints = nil): TMusicBlendPlan;
{ Summarizes dimensional provenance (which parent supplied identity vs which
  widened available choices) purely from the blend plan. }
function SummarizeMusicBlendDimensions(const APlan: TMusicBlendPlan): TMusicBlendDimensionProvenances;
{ Checks explicit relationship constraints for contradictory hard locks vs
  soft preference disagreements (pure portable contract, WFC-free). }
function CheckMusicBlendConstraintConflicts(const APlan: TMusicBlendPlan): TMusicBlendConflicts;
function HasHardMusicBlendConflict(const AConflicts: TMusicBlendConflicts): Boolean;

function DefaultMusicBlendPlan(const AProviders, AParts: Integer): TMusicBlendPlan;
procedure ValidateMusicBlendPlan(const APlan: TMusicBlendPlan;
  const AProviders, AParts: Integer);
function CopyMusicBlendPlan(const APlan: TMusicBlendPlan): TMusicBlendPlan;
{ Exact ratios when representable. Otherwise use the nearest bounded
  fraction, preferring the smallest whole-number pair on ties. }
procedure MusicBlendWeights(const ARightPercent: Integer; out ALeft, ARight: Integer);
function MusicBlendPeriod(const ALeftUs, ARightUs, ALeftWeight, ARightWeight: Integer): Integer;
function MusicBlendTempo(const AMode: TMusicBlendTempo; const ABaseParent: Integer;
  const AProviders: array of TMusicBlendProvider; const ALeftUs, ARightUs: Integer): Integer;
{ Both tails use the same sample clock. Timing/base, master, instruments and
  part effects retain their selected parent's tail. Music weights, expression
  and form do not select sound tails. No model or instrument needs opening. }
function MusicBlendSoundTailFrames(const ABaseParent, AMasterParent: Integer;
  const AParts: array of TMusicBlendPart;
  const ALeftFrames, ARightFrames: Int64): Int64;

implementation

uses SysUtils, Math, pythian.audio, pythian.time;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

procedure Parent(const AValue: Integer; const AName: String);
begin
  Need((AValue = 0) or (AValue = 1), 'Choose style A or B for ' + AName);
end;

function ChooseStr(const ACond: Boolean; const ATrue, AFalse: String): String;
begin
  if ACond then Result := ATrue else Result := AFalse;
end;

function ChooseInt(const ACond: Boolean; const ATrue, AFalse: Integer): Integer;
begin
  if ACond then Result := ATrue else Result := AFalse;
end;

function MusicBlendDimensionName(const ADim: TMusicBlendDimension): String;
begin
  case ADim of
    mbdHarmony:     Result := 'harmony';
    mbdRhythm:      Result := 'rhythm';
    mbdMelody:      Result := 'melody';
    mbdExpression:  Result := 'expression';
    mbdForm:        Result := 'form';
    mbdSound:       Result := 'sound';
    mbdInstruments: Result := 'instruments';
  else
    Result := 'harmony';
  end;
end;

function TryParseMusicBlendDimension(const AName: String; out ADim: TMusicBlendDimension): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AName));
  Result := True;
  if S = 'harmony' then ADim := mbdHarmony
  else if S = 'rhythm' then ADim := mbdRhythm
  else if S = 'melody' then ADim := mbdMelody
  else if S = 'expression' then ADim := mbdExpression
  else if S = 'form' then ADim := mbdForm
  else if S = 'sound' then ADim := mbdSound
  else if (S = 'instruments') or (S = 'instrument') then ADim := mbdInstruments
  else
  begin
    ADim := mbdHarmony;
    Result := False;
  end;
end;

function MusicBlendContributionRoleName(const ARole: TMusicBlendContributionRole): String;
begin
  case ARole of
    mbcrLeftOnly:               Result := 'parent_a_only';
    mbcrLeftIdentityRightEnrich: Result := 'parent_a_identity_parent_b_enrichment';
    mbcrSharedIdentity:         Result := 'shared_identity';
    mbcrRightIdentityLeftEnrich: Result := 'parent_b_identity_parent_a_enrichment';
    mbcrRightOnly:              Result := 'parent_b_only';
  else
    Result := 'shared_identity';
  end;
end;

function MusicBlendRelationshipModeName(const AMode: TMusicBlendRelationshipMode): String;
begin
  if AMode = mbrmLock then Result := 'explicit_lock'
  else Result := 'learned_preference';
end;

function DefaultMusicBlendDimensions(const AIdentityPercent: Integer;
  const AEnrichmentPercent: Integer): TMusicBlendDimensions;
var
  D: TMusicBlendDimension;
  LId, LEnr: Integer;
begin
  LId := Max(0, Min(100, AIdentityPercent));
  LEnr := Max(0, Min(100, AEnrichmentPercent));
  for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
  begin
    Result[D].IdentityPercent := LId;
    Result[D].EnrichmentPercent := LEnr;
    Result[D].LockMode := mbrmPreference;
    Result[D].LockedParent := -1;
  end;
end;

procedure MusicBlendIdentityEnrichmentWeights(const AIdentityPercent, AEnrichmentPercent: Integer;
  out ALeft, ARight: Integer; out ARole: TMusicBlendContributionRole);
var
  LId, LEnr, LSec, LL, LR: Integer;
begin
  Need((AIdentityPercent >= 0) and (AIdentityPercent <= 100),
    'Identity percentage must be 0..100');
  Need((AEnrichmentPercent >= 0) and (AEnrichmentPercent <= 100),
    'Enrichment percentage must be 0..100');
  LId := AIdentityPercent;
  LEnr := AEnrichmentPercent;
  if LId = 0 then
  begin
    ALeft := MaximumMusicBlendWeight;
    if LEnr = 0 then
    begin
      ARight := 0;
      ARole := mbcrLeftOnly;
    end
    else
    begin
      { Secondary parent stays strictly subordinate (<= 12/64) so it widens
        the available WFC transitions/vocabulary without taking over identity. }
      ARight := Max(1, (LEnr * 12 + 50) div 100);
      ARole := mbcrLeftIdentityRightEnrich;
    end;
    Exit;
  end;
  if LId = 100 then
  begin
    ARight := MaximumMusicBlendWeight;
    if LEnr = 0 then
    begin
      ALeft := 0;
      ARole := mbcrRightOnly;
    end
    else
    begin
      ALeft := Max(1, (LEnr * 12 + 50) div 100);
      ARole := mbcrRightIdentityLeftEnrich;
    end;
    Exit;
  end;
  LL := Max(1, ((100 - LId) * MaximumMusicBlendWeight + 50) div 100);
  LR := Max(1, (LId * MaximumMusicBlendWeight + 50) div 100);
  if LId < 40 then
  begin
    ALeft := MaximumMusicBlendWeight;
    LSec := LR;
    if LEnr < 50 then
      LSec := Max(1, (LSec * (50 + LEnr) + 50) div 100)
    else if LEnr > 50 then
      LSec := Min(MaximumMusicBlendWeight - 8, LSec + ((LEnr - 50) * 8 + 25) div 50);
    ARight := Max(1, Min(MaximumMusicBlendWeight, LSec));
    ARole := mbcrLeftIdentityRightEnrich;
  end
  else if LId > 60 then
  begin
    ARight := MaximumMusicBlendWeight;
    LSec := LL;
    if LEnr < 50 then
      LSec := Max(1, (LSec * (50 + LEnr) + 50) div 100)
    else if LEnr > 50 then
      LSec := Min(MaximumMusicBlendWeight - 8, LSec + ((LEnr - 50) * 8 + 25) div 50);
    ALeft := Max(1, Min(MaximumMusicBlendWeight, LSec));
    ARole := mbcrRightIdentityLeftEnrich;
  end
  else
  begin
    ALeft := Max(1, Min(MaximumMusicBlendWeight, LL));
    ARight := Max(1, Min(MaximumMusicBlendWeight, LR));
    ARole := mbcrSharedIdentity;
  end;
end;

function ResolveControlParentForDim(const ACtrl: TMusicBlendDimensionControl): Integer;
begin
  if (ACtrl.LockMode = mbrmLock) and ((ACtrl.LockedParent = 0) or (ACtrl.LockedParent = 1)) then
    Exit(ACtrl.LockedParent);
  if ACtrl.IdentityPercent > 50 then Exit(1);
  Result := 0;
end;

procedure ResolveMusicBlendDimensionWeights(const ACtrl: TMusicBlendDimensionControl;
  out ALeft, ARight: Integer; out ARole: TMusicBlendContributionRole;
  out ADonorOnlyScale01: Double);
var
  LEffIdentity: Integer;
begin
  Need((ACtrl.IdentityPercent >= 0) and (ACtrl.IdentityPercent <= 100),
    'Identity percentage must be 0..100');
  Need((ACtrl.EnrichmentPercent >= 0) and (ACtrl.EnrichmentPercent <= 100),
    'Enrichment percentage must be 0..100');
  Need((ACtrl.LockedParent >= -1) and (ACtrl.LockedParent <= 1),
    'Locked parent must be -1, 0 or 1');
  ADonorOnlyScale01 := ACtrl.EnrichmentPercent / 100.0;
  if (ACtrl.LockMode = mbrmLock) and ((ACtrl.LockedParent = 0) or (ACtrl.LockedParent = 1)) then
  begin
    LEffIdentity := ChooseInt(ACtrl.LockedParent = 0, 0, 100);
    MusicBlendIdentityEnrichmentWeights(LEffIdentity, ACtrl.EnrichmentPercent, ALeft, ARight, ARole);
  end
  else
    MusicBlendIdentityEnrichmentWeights(ACtrl.IdentityPercent, ACtrl.EnrichmentPercent,
      ALeft, ARight, ARole);
end;

function BuildMusicBlendPlanFromDimensions(const ADimensions: TMusicBlendDimensions;
  const ATempoMode: TMusicBlendTempo; const AContext: TMusicBlendContext;
  const AConstraints: TMusicBlendRelationshipConstraints): TMusicBlendPlan;
var
  LRole: TMusicBlendContributionRole;
  LHarmL, LHarmR, LRhyL, LRhyR, LMelL, LMelR, LCtxL, LCtxR: Integer;
  LHarmCtrl, LRhyCtrl, LMelCtrl, LExprParent, LFormParent, LSoundParent, LInstParent: Integer;
  LDummyScale: Double;
  D: TMusicBlendDimension;
  I: Integer;
  LAnyEnrich: Boolean;
begin
  Result := DefaultMusicBlendPlan(9, 6);
  Result.HasDimensions := True;
  Result.Dimensions := ADimensions;
  Result.TempoMode := ATempoMode;
  Result.Context := AContext;

  for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
  begin
    Need((ADimensions[D].IdentityPercent >= 0) and (ADimensions[D].IdentityPercent <= 100),
      'Dimension identity_percent out of range: ' + MusicBlendDimensionName(D));
    Need((ADimensions[D].EnrichmentPercent >= 0) and (ADimensions[D].EnrichmentPercent <= 100),
      'Dimension enrichment_percent out of range: ' + MusicBlendDimensionName(D));
    Need((ADimensions[D].LockedParent >= -1) and (ADimensions[D].LockedParent <= 1),
      'Dimension locked_parent must be -1, 0 or 1: ' + MusicBlendDimensionName(D));
  end;

  ResolveMusicBlendDimensionWeights(ADimensions[mbdHarmony], LHarmL, LHarmR, LRole, LDummyScale);
  ResolveMusicBlendDimensionWeights(ADimensions[mbdRhythm], LRhyL, LRhyR, LRole, LDummyScale);
  ResolveMusicBlendDimensionWeights(ADimensions[mbdMelody], LMelL, LMelR, LRole, LDummyScale);

  LHarmCtrl := ResolveControlParentForDim(ADimensions[mbdHarmony]);
  LRhyCtrl := ResolveControlParentForDim(ADimensions[mbdRhythm]);
  LMelCtrl := ResolveControlParentForDim(ADimensions[mbdMelody]);
  LExprParent := ResolveControlParentForDim(ADimensions[mbdExpression]);
  LFormParent := ResolveControlParentForDim(ADimensions[mbdForm]);
  LSoundParent := ResolveControlParentForDim(ADimensions[mbdSound]);
  LInstParent := ResolveControlParentForDim(ADimensions[mbdInstruments]);

  { Joint context combines harmony and rhythm weights while ensuring positivity. }
  LCtxL := Max(0, Min(MaximumMusicBlendWeight, (LHarmL + LRhyL + 1) div 2));
  LCtxR := Max(0, Min(MaximumMusicBlendWeight, (LHarmR + LRhyR + 1) div 2));
  if (LCtxL = 0) and (LCtxR = 0) then LCtxL := 1;

  { Canonical 9-provider Studio layout:
    0=harmony, 1=rhythm, 2=bass, 3=harmony_voice, 4=lead, 5=musical_context,
    6=kick, 7=snare, 8=hat }
  Result.Providers[0].LeftWeight := LHarmL; Result.Providers[0].RightWeight := LHarmR; Result.Providers[0].ControlParent := LHarmCtrl;
  Result.Providers[1].LeftWeight := LRhyL;  Result.Providers[1].RightWeight := LRhyR;  Result.Providers[1].ControlParent := LRhyCtrl;
  Result.Providers[2].LeftWeight := LRhyL;  Result.Providers[2].RightWeight := LRhyR;  Result.Providers[2].ControlParent := LRhyCtrl;
  Result.Providers[3].LeftWeight := LHarmL; Result.Providers[3].RightWeight := LHarmR; Result.Providers[3].ControlParent := LHarmCtrl;
  Result.Providers[4].LeftWeight := LMelL;  Result.Providers[4].RightWeight := LMelR;  Result.Providers[4].ControlParent := LMelCtrl;
  Result.Providers[5].LeftWeight := LCtxL;  Result.Providers[5].RightWeight := LCtxR;  Result.Providers[5].ControlParent := LHarmCtrl;
  Result.Providers[6].LeftWeight := LRhyL;  Result.Providers[6].RightWeight := LRhyR;  Result.Providers[6].ControlParent := LRhyCtrl;
  Result.Providers[7].LeftWeight := LRhyL;  Result.Providers[7].RightWeight := LRhyR;  Result.Providers[7].ControlParent := LRhyCtrl;
  Result.Providers[8].LeftWeight := LRhyL;  Result.Providers[8].RightWeight := LRhyR;  Result.Providers[8].ControlParent := LRhyCtrl;

  Result.BaseParent := LInstParent;
  Result.MasterParent := LSoundParent;
  Result.FormParent := LFormParent;
  LAnyEnrich := (ADimensions[mbdHarmony].EnrichmentPercent > 0) or
                (ADimensions[mbdRhythm].EnrichmentPercent > 0) or
                (ADimensions[mbdMelody].EnrichmentPercent > 0);
  Result.UnionPitchRanges := LAnyEnrich;

  for I := 0 to 5 do
  begin
    Result.Parts[I].InstrumentParent := LInstParent;
    Result.Parts[I].EffectsParent := LSoundParent;
    Result.Parts[I].ExpressionParent := LExprParent;
  end;

  SetLength(Result.Constraints, Length(AConstraints));
  for I := 0 to High(AConstraints) do
  begin
    Result.Constraints[I] := AConstraints[I];
    Result.Constraints[I].AllowedTokens := Copy(AConstraints[I].AllowedTokens);
  end;
  ValidateMusicBlendPlan(Result, 9, 6);
end;

function SummarizeMusicBlendDimensions(const APlan: TMusicBlendPlan): TMusicBlendDimensionProvenances;
var
  D: TMusicBlendDimension;
  LDims: TMusicBlendDimensions;
  LL, LR: Integer;
  LRole: TMusicBlendContributionRole;
  LDonorScale: Double;
begin
  if APlan.HasDimensions then
    LDims := APlan.Dimensions
  else
  begin
    LDims := DefaultMusicBlendDimensions(50, ChooseInt(APlan.UnionPitchRanges, 50, 0));
    if Length(APlan.Providers) >= 5 then
    begin
      if APlan.Providers[0].LeftWeight + APlan.Providers[0].RightWeight > 0 then
        LDims[mbdHarmony].IdentityPercent :=
          (APlan.Providers[0].RightWeight * 100) div (APlan.Providers[0].LeftWeight + APlan.Providers[0].RightWeight);
      if APlan.Providers[1].LeftWeight + APlan.Providers[1].RightWeight > 0 then
        LDims[mbdRhythm].IdentityPercent :=
          (APlan.Providers[1].RightWeight * 100) div (APlan.Providers[1].LeftWeight + APlan.Providers[1].RightWeight);
      if APlan.Providers[4].LeftWeight + APlan.Providers[4].RightWeight > 0 then
        LDims[mbdMelody].IdentityPercent :=
          (APlan.Providers[4].RightWeight * 100) div (APlan.Providers[4].LeftWeight + APlan.Providers[4].RightWeight);
    end;
    LDims[mbdForm].IdentityPercent := ChooseInt(APlan.FormParent = 1, 100, 0);
    LDims[mbdSound].IdentityPercent := ChooseInt(APlan.MasterParent = 1, 100, 0);
    LDims[mbdInstruments].IdentityPercent := ChooseInt(APlan.BaseParent = 1, 100, 0);
    if Length(APlan.Parts) > 0 then
      LDims[mbdExpression].IdentityPercent := ChooseInt(APlan.Parts[0].ExpressionParent = 1, 100, 0);
  end;

  for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
  begin
    Result[D] := Default(TMusicBlendDimensionProvenance);
    Result[D].Dimension := D;
    Result[D].IdentityPercent := LDims[D].IdentityPercent;
    Result[D].EnrichmentPercent := LDims[D].EnrichmentPercent;
    Result[D].LockMode := LDims[D].LockMode;
    Result[D].LockedParent := LDims[D].LockedParent;
    ResolveMusicBlendDimensionWeights(LDims[D], LL, LR, LRole, LDonorScale);
    Result[D].DonorOnlyScale01 := LDonorScale;
    Result[D].LeftWeight := LL;
    Result[D].RightWeight := LR;
    Result[D].Role := LRole;
    case LRole of
      mbcrLeftOnly:
      begin
        Result[D].PrimaryParent := 0;
        Result[D].EnrichmentParent := -1;
        Result[D].VocabularyWidened := False;
      end;
      mbcrLeftIdentityRightEnrich:
      begin
        Result[D].PrimaryParent := 0;
        Result[D].EnrichmentParent := 1;
        Result[D].VocabularyWidened := LDims[D].EnrichmentPercent > 0;
      end;
      mbcrSharedIdentity:
      begin
        Result[D].PrimaryParent := -1;
        Result[D].EnrichmentParent := ChooseInt(LDims[D].EnrichmentPercent > 0, 2, -1);
        Result[D].VocabularyWidened := LDims[D].EnrichmentPercent > 0;
      end;
      mbcrRightIdentityLeftEnrich:
      begin
        Result[D].PrimaryParent := 1;
        Result[D].EnrichmentParent := 0;
        Result[D].VocabularyWidened := LDims[D].EnrichmentPercent > 0;
      end;
      mbcrRightOnly:
      begin
        Result[D].PrimaryParent := 1;
        Result[D].EnrichmentParent := -1;
        Result[D].VocabularyWidened := False;
      end;
    end;
  end;
end;

function TokensHaveIntersection(const A, B: array of String): Boolean;
var
  I, J: Integer;
begin
  for I := 0 to High(A) do
    for J := 0 to High(B) do
      if A[I] = B[J] then Exit(True);
  Result := False;
end;

function CheckMusicBlendConstraintConflicts(const APlan: TMusicBlendPlan): TMusicBlendConflicts;
var
  I, J, N: Integer;
  CA, CB: TMusicBlendRelationshipConstraint;
  LConflict: TMusicBlendConflict;
  LHasTokenConflict, LHasPitchConflict, LHasSideConflict: Boolean;
  LMinP, LMaxP: Integer;
begin
  Result := nil;
  for I := 0 to High(APlan.Constraints) do
  begin
    CA := APlan.Constraints[I];
    for J := I + 1 to High(APlan.Constraints) do
    begin
      CB := APlan.Constraints[J];
      if (CA.Dimension <> CB.Dimension) then Continue;
      if (CA.ProviderIndex >= 0) and (CB.ProviderIndex >= 0) and
         (CA.ProviderIndex <> CB.ProviderIndex) then Continue;

      LHasTokenConflict := (Length(CA.AllowedTokens) > 0) and (Length(CB.AllowedTokens) > 0) and
        (not TokensHaveIntersection(CA.AllowedTokens, CB.AllowedTokens));
      LMinP := Max(ChooseInt(CA.MinPitch >= 0, CA.MinPitch, 0), ChooseInt(CB.MinPitch >= 0, CB.MinPitch, 0));
      LMaxP := Min(ChooseInt(CA.MaxPitch >= 0, CA.MaxPitch, 127), ChooseInt(CB.MaxPitch >= 0, CB.MaxPitch, 127));
      LHasPitchConflict := ((CA.MinPitch >= 0) or (CA.MaxPitch >= 0)) and
        ((CB.MinPitch >= 0) or (CB.MaxPitch >= 0)) and (LMinP > LMaxP);
      LHasSideConflict := (CA.ParentSide <> CB.ParentSide) and
        (Length(CA.AllowedTokens) = 0) and (Length(CB.AllowedTokens) = 0) and
        (CA.MinPitch < 0) and (CA.MaxPitch < 0) and (CB.MinPitch < 0) and (CB.MaxPitch < 0);

      if not (LHasTokenConflict or LHasPitchConflict or LHasSideConflict) then Continue;

      LConflict := Default(TMusicBlendConflict);
      LConflict.Dimension := CA.Dimension;
      if CA.ProviderIndex >= 0 then
        LConflict.ProviderKey := 'provider-' + IntToStr(CA.ProviderIndex)
      else if CB.ProviderIndex >= 0 then
        LConflict.ProviderKey := 'provider-' + IntToStr(CB.ProviderIndex)
      else
        LConflict.ProviderKey := MusicBlendDimensionName(CA.Dimension);
      LConflict.LeftLabel := ChooseStr(CA.LabelText <> '', CA.LabelText,
        MusicBlendDimensionName(CA.Dimension) + ' parent ' + ChooseStr(CA.ParentSide = 0, 'A', 'B'));
      LConflict.RightLabel := ChooseStr(CB.LabelText <> '', CB.LabelText,
        MusicBlendDimensionName(CB.Dimension) + ' parent ' + ChooseStr(CB.ParentSide = 0, 'A', 'B'));
      LConflict.IsHardConflict := (CA.Mode = mbrmLock) and (CB.Mode = mbrmLock);

      if LHasTokenConflict then
        LConflict.Reason := 'Disjoint allowed token sets between "' + LConflict.LeftLabel +
          '" and "' + LConflict.RightLabel + '"'
      else if LHasPitchConflict then
        LConflict.Reason := Format('Empty pitch range intersection (%d > %d) between "%s" and "%s"',
          [LMinP, LMaxP, LConflict.LeftLabel, LConflict.RightLabel])
      else
        LConflict.Reason := 'Opposite exclusive parent bindings (A vs B) on ' +
          MusicBlendDimensionName(CA.Dimension);

      if LConflict.IsHardConflict then
        LConflict.SuggestedRelaxation := 'Downgrade "' + LConflict.RightLabel +
          '" (or "' + LConflict.LeftLabel + '") from explicit_lock to learned_preference so WFC can explore valid alternatives'
      else
        LConflict.SuggestedRelaxation := 'Soft preference tension; WFC will satisfy the locked or higher-weighted parent while retaining alternatives';

      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := LConflict;
    end;
  end;
end;

function HasHardMusicBlendConflict(const AConflicts: TMusicBlendConflicts): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AConflicts) do
    if AConflicts[I].IsHardConflict then Exit(True);
  Result := False;
end;

procedure MusicBlendWeights(const ARightPercent: Integer; out ALeft, ARight: Integer);
var
  Total, Right, Delta, Best, Denominator: Integer;
begin
  Need((ARightPercent >= 0) and (ARightPercent <= 100), 'Choose a blend percentage from 0 to 100');
  Best := 101;
  Denominator := 1;
  for Total := 1 to 2 * MaximumMusicBlendWeight do
  begin
    Right := (ARightPercent * Total + 50) div 100;
    if (Right > MaximumMusicBlendWeight) or (Total - Right > MaximumMusicBlendWeight) then Continue;
    Delta := Abs(Right * 100 - Total * ARightPercent);
    if Delta * Denominator >= Best * Total then Continue;
    Best := Delta;
    Denominator := Total;
    ALeft := Total - Right;
    ARight := Right;
    if Delta = 0 then Exit;
  end;
end;

function MusicBlendPeriod(const ALeftUs, ARightUs, ALeftWeight, ARightWeight: Integer): Integer;
var
  Total: Integer;
begin
  Need((ALeftUs > 0) and (ARightUs > 0), 'Both styles need a positive quarter-note duration');
  Need((ALeftWeight >= 0) and (ALeftWeight <= 256 * MaximumMusicBlendWeight) and
    (ARightWeight >= 0) and (ARightWeight <= 256 * MaximumMusicBlendWeight),
    'Invalid tempo weights');
  Total := ALeftWeight + ARightWeight;
  Need(Total > 0, 'Choose at least one tempo source');
  Result := (Int64(ALeftUs) * ALeftWeight + Int64(ARightUs) * ARightWeight + Total div 2) div Total;
end;

function MusicBlendTempo(const AMode: TMusicBlendTempo; const ABaseParent: Integer;
  const AProviders: array of TMusicBlendProvider; const ALeftUs, ARightUs: Integer): Integer;
var
  I, Left, Right: Integer;
begin
  Parent(ABaseParent, 'base settings');
  case AMode of
    mbtBase: if ABaseParent = 0 then Exit(ALeftUs) else Exit(ARightUs);
    mbtLeft: Exit(ALeftUs);
    mbtRight: Exit(ARightUs);
    mbtWeighted: ;
  else
    raise EAudio.Create('Unknown blend tempo choice');
  end;
  { Use the same total provider weights as the saved style graph. The
    source clocks in the observation ledger remain in recording time. }
  Left := 0;
  Right := 0;
  for I := 0 to High(AProviders) do
  begin
    Inc(Left, AProviders[I].LeftWeight);
    Inc(Right, AProviders[I].RightWeight);
  end;
  Result := MusicBlendPeriod(ALeftUs, ARightUs, Left, Right);
end;

procedure ValidateMusicBlendPlan(const APlan: TMusicBlendPlan;
  const AProviders, AParts: Integer);
var
  I: Integer;
begin
  Need((AProviders > 0) and (AParts > 0) and
    (Length(APlan.Providers) = AProviders) and (Length(APlan.Parts) = AParts),
    'Blend choices must match every musical provider and part');
  Parent(APlan.BaseParent, 'base settings');
  Need(APlan.TempoMode in [mbtBase, mbtWeighted, mbtLeft, mbtRight], 'Unknown tempo choice');
  Parent(APlan.MasterParent, 'master effects');
  Parent(APlan.FormParent, 'song sections');
  Need(APlan.Context in [mbcKeepBase, mbcDrivenRole, mbcAllRoles],
    'Choose how the shared musical context connects to parts');
  for I := 0 to High(APlan.Providers) do
  begin
    Need((APlan.Providers[I].LeftWeight >= 0) and
      (APlan.Providers[I].LeftWeight <= MaximumMusicBlendWeight) and
      (APlan.Providers[I].RightWeight >= 0) and
      (APlan.Providers[I].RightWeight <= MaximumMusicBlendWeight),
      'Musical weights must be whole numbers from 0 to 64');
    Need((APlan.Providers[I].LeftWeight > 0) or (APlan.Providers[I].RightWeight > 0),
      'Give style A or B a positive weight for musical provider ' + IntToStr(I + 1));
    Parent(APlan.Providers[I].ControlParent, 'musical rules');
  end;
  for I := 0 to High(APlan.Parts) do
  begin
    Parent(APlan.Parts[I].InstrumentParent, 'instrument');
    Parent(APlan.Parts[I].EffectsParent, 'part effects');
    Parent(APlan.Parts[I].ExpressionParent, 'expression');
  end;
end;

function DefaultMusicBlendPlan(const AProviders, AParts: Integer): TMusicBlendPlan;
var
  I: Integer;
begin
  Need((AProviders > 0) and (AProviders <= 256) and
    (AParts > 0) and (AParts <= 256), 'A blend needs bounded provider and part counts');
  Result := Default(TMusicBlendPlan);
  SetLength(Result.Providers, AProviders);
  SetLength(Result.Parts, AParts);
  for I := 0 to AProviders - 1 do
  begin
    Result.Providers[I].LeftWeight := 1;
    Result.Providers[I].RightWeight := 1;
  end;
end;

function CopyMusicBlendPlan(const APlan: TMusicBlendPlan): TMusicBlendPlan;
var
  I: Integer;
begin
  ValidateMusicBlendPlan(APlan, Length(APlan.Providers), Length(APlan.Parts));
  Result := APlan;
  Result.Providers := nil;
  Result.Parts := nil;
  SetLength(Result.Providers, Length(APlan.Providers));
  SetLength(Result.Parts, Length(APlan.Parts));
  for I := 0 to High(APlan.Providers) do
  begin
    Result.Providers[I] := APlan.Providers[I];
  end;
  for I := 0 to High(APlan.Parts) do
  begin
    Result.Parts[I] := APlan.Parts[I];
  end;
  Result.Constraints := nil;
  SetLength(Result.Constraints, Length(APlan.Constraints));
  for I := 0 to High(APlan.Constraints) do
  begin
    Result.Constraints[I] := APlan.Constraints[I];
    Result.Constraints[I].AllowedTokens := Copy(APlan.Constraints[I].AllowedTokens);
  end;
end;

function MusicBlendSoundTailFrames(const ABaseParent, AMasterParent: Integer;
  const AParts: array of TMusicBlendPart;
  const ALeftFrames, ARightFrames: Int64): Int64;
var
  LTails: array[0..1] of Int64;
  I: Integer;
  procedure Include(const AParent: Integer);
  begin
    Parent(AParent, 'sound tail');
    if LTails[AParent] > Result then
    begin
      Result := LTails[AParent];
    end;
  end;
begin
  RequireExactTimingCounter(ALeftFrames, 'Style A sound tail');
  RequireExactTimingCounter(ARightFrames, 'Style B sound tail');
  Need((ALeftFrames >= 0) and (ARightFrames >= 0), 'Sound tails cannot be negative');
  Need((Length(AParts) > 0) and (Length(AParts) <= 256), 'Choose bounded blend parts');
  LTails[0] := ALeftFrames;
  LTails[1] := ARightFrames;
  Result := 0;
  Include(ABaseParent);
  Include(AMasterParent);
  for I := 0 to High(AParts) do
  begin
    Include(AParts[I].InstrumentParent);
    Include(AParts[I].EffectsParent);
  end;
end;

end.
