(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.instrumental.blend;

{$mode delphi}{$H+}

interface

uses pythian.music.blend, pythian.progress, pythian.wfc.semantic.style;

type
  TInstrumentalBlendAnalysis = record
    Provenance: TMusicBlendDimensionProvenances;
    Conflicts: TMusicBlendConflicts;
    HasHardConflict: Boolean;
    HasSoftUncertainty: Boolean;
    TotalWidenedTokens: Integer;
  end;

{ Analyzes dimensional identity/enrichment provenance, vocabulary widening,
  and preference-vs-lock conflicts against two actual saved semantic styles.
  Read-only; never mutates either parent style. }
function AnalyzeInstrumentalStyleBlend(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan;
  const AProgress: TWorkProgressCallback = nil): TInstrumentalBlendAnalysis;

{ transport-free binding of the shared musical choice contract to the
  primary semantic factory. No new learner, codec or vocabulary alignment path.
  Repeated source evidence keeps the primary maximum policy, not double counts.
  Hard contradictory relationship locks reject explicitly with conflict detail. }
function BlendInstrumentalStyles(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan; const ALabel: String;
  const AProgress: TWorkProgressCallback = nil;
  const AAllowExplicitOverlap: Boolean = False): TSemanticStyle;

implementation

uses SysUtils, Math, StrUtils, Types, pythian.audio, wfc_model, wfc_sequence, wfc_sequence_text,
  pythian.wfc.layers, pythian.wfc.instrumental.policy, pythian.wfc.instrumental.stream;

function DimForProviderIndex(const AIdx: Integer): TMusicBlendDimension;
begin
  case AIdx of
    0, 3, 5: Result := mbdHarmony;
    1, 2, 6, 7, 8: Result := mbdRhythm;
    4: Result := mbdMelody;
  else
    Result := mbdHarmony;
  end;
end;

function ProviderIndicesForDim(const ADim: TMusicBlendDimension; const ACount: Integer): TIntegerDynArray;
var
  I, N: Integer;
begin
  Result := nil;
  for I := 0 to ACount - 1 do
    if DimForProviderIndex(I) = ADim then
    begin
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := I;
    end;
end;

function ExtractModelTokens(const AModelText: String): TWfcModelTokens;
var
  LM: TWfcSequenceModel;
  I: Integer;
begin
  Result := nil;
  LM := DecodeWfcSequenceText(AModelText);
  try
    SetLength(Result, LM.PublicTokenCount);
    for I := 0 to LM.PublicTokenCount - 1 do
      Result[I] := LM.PublicTokenAt(I);
  finally
    LM.Free;
  end;
end;

function ContainsWfcToken(const ATokens: TWfcModelTokens; const AToken: String): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ATokens) do
    if String(ATokens[I]) = AToken then Exit(True);
  Result := False;
end;

function ContainsStrToken(const ATokens: array of String; const AToken: String): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ATokens) do
    if ATokens[I] = AToken then Exit(True);
  Result := False;
end;

function IntersectWfcStrTokens(const A: TWfcModelTokens; const B: array of String): TWfcModelTokens;
var
  I, N: Integer;
begin
  Result := nil;
  for I := 0 to High(A) do
    if ContainsStrToken(B, String(A[I])) and (not ContainsWfcToken(Result, String(A[I]))) then
    begin
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := A[I];
    end;
end;

function IntersectWfcTokens(const A, B: TWfcModelTokens): TWfcModelTokens;
var
  I, N: Integer;
begin
  Result := nil;
  for I := 0 to High(A) do
    if ContainsWfcToken(B, String(A[I])) and (not ContainsWfcToken(Result, String(A[I]))) then
    begin
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := A[I];
    end;
end;

{ Verifies that restricting AModelText to AAllowed tokens leaves at least one
  viable start state with a closed loop of valid transitions (no dead ends). }
function ModelHasClosedTransitionInTokens(const AModelText: String;
  const AAllowed: TWfcModelTokens): Boolean;
var
  LM: TWfcSequenceModel;
  LAlive: array of Boolean;
  S, T, LTokIdx: Integer;
  LChanged, LHasOut, LHasStart: Boolean;
begin
  Result := False;
  if Length(AAllowed) = 0 then Exit;
  LM := DecodeWfcSequenceText(AModelText);
  try
    if LM.StateCount <= 0 then Exit;
    SetLength(LAlive, LM.StateCount);
    for S := 0 to LM.StateCount - 1 do
    begin
      LTokIdx := LM.StateEmittedTokenIndexAt(S);
      LAlive[S] := (LTokIdx >= 0) and (LTokIdx < LM.PublicTokenCount) and
        ContainsWfcToken(AAllowed, String(LM.PublicTokenAt(LTokIdx)));
    end;
    repeat
      LChanged := False;
      for S := 0 to LM.StateCount - 1 do
      begin
        if not LAlive[S] then Continue;
        LHasOut := False;
        for T := 0 to LM.StateCount - 1 do
          if LAlive[T] and LM.StatesCompatible(S, T) then
          begin
            LHasOut := True;
            Break;
          end;
        if not LHasOut then
        begin
          LAlive[S] := False;
          LChanged := True;
        end;
      end;
    until not LChanged;
    LHasStart := False;
    for S := 0 to LM.StateCount - 1 do
      if LAlive[S] and ((LM.StartCountAt(S) > 0) or (LM.StateObservationCountAt(S) > 0)) then
      begin
        LHasStart := True;
        Break;
      end;
    Result := LHasStart;
  finally
    LM.Free;
  end;
end;

function AnalyzeInstrumentalStyleBlend(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan;
  const AProgress: TWorkProgressCallback): TInstrumentalBlendAnalysis;
var
  LLeftDef, LRightDef: TSemanticStyleDefinition;
  LToksL, LToksR, LShared, LUnion, LCurDomain, LNextDomain: TWfcModelTokens;
  LProvIdx, I, J, K, N, LAdded, LCount, LCtrlParent: Integer;
  LDim: TMusicBlendDimension;
  LC: TMusicBlendRelationshipConstraint;
  LConflict: TMusicBlendConflict;
  LHasLeft, LHasRight, LSharedOnly: Boolean;
  LCtrlScopes: TInstrumentalControlScopes;
begin
  Result := Default(TInstrumentalBlendAnalysis);
  if (ALeft = nil) or (ARight = nil) then
    raise EAudio.Create('AnalyzeInstrumentalStyleBlend requires two saved styles');
  ValidateMusicBlendPlan(APlan, Length(APlan.Providers), Length(APlan.Parts));
  Result.Provenance := SummarizeMusicBlendDimensions(APlan);
  Result.Conflicts := CheckMusicBlendConstraintConflicts(APlan);

  LLeftDef := ALeft.CopyDefinition(AProgress);
  LRightDef := ARight.CopyDefinition(AProgress);
  LCount := Min(Length(LLeftDef.Providers), Length(LRightDef.Providers));
  LCount := Min(LCount, Length(APlan.Providers));
  J := 0;

  { Measure actual token vocabulary widening per musical dimension }
  for LProvIdx := 0 to LCount - 1 do
  begin
    LDim := DimForProviderIndex(LProvIdx);
    LToksL := ExtractModelTokens(LLeftDef.Providers[LProvIdx].ModelText);
    LToksR := ExtractModelTokens(LRightDef.Providers[LProvIdx].ModelText);
    LShared := IntersectWfcTokens(LToksL, LToksR);
    LHasLeft := APlan.Providers[LProvIdx].LeftWeight > 0;
    LHasRight := APlan.Providers[LProvIdx].RightWeight > 0;
    Inc(Result.Provenance[LDim].LeftTokenCount, Length(LToksL));
    Inc(Result.Provenance[LDim].RightTokenCount, Length(LToksR));

    LSharedOnly := LHasLeft and LHasRight and
      (Result.Provenance[LDim].PrimaryParent = -1) and
      (Result.Provenance[LDim].DonorOnlyScale01 <= 1e-6) and
      (Length(LShared) > 0);

    LUnion := nil;
    if LSharedOnly then
      LUnion := Copy(LShared)
    else
    begin
      if LHasLeft then
        for I := 0 to High(LToksL) do
          if not ContainsWfcToken(LUnion, String(LToksL[I])) then
          begin
            N := Length(LUnion); SetLength(LUnion, N + 1); LUnion[N] := LToksL[I];
          end;
      if LHasRight then
        for I := 0 to High(LToksR) do
          if not ContainsWfcToken(LUnion, String(LToksR[I])) then
          begin
            N := Length(LUnion); SetLength(LUnion, N + 1); LUnion[N] := LToksR[I];
          end;
    end;
    Inc(Result.Provenance[LDim].ChildTokenCount, Length(LUnion));

    LAdded := 0;
    if LHasLeft and LHasRight and (not LSharedOnly) then
    begin
      if Result.Provenance[LDim].PrimaryParent = 0 then
      begin
        for I := 0 to High(LToksR) do
          if not ContainsWfcToken(LToksL, String(LToksR[I])) then Inc(LAdded);
      end
      else if Result.Provenance[LDim].PrimaryParent = 1 then
      begin
        for I := 0 to High(LToksL) do
          if not ContainsWfcToken(LToksR, String(LToksL[I])) then Inc(LAdded);
      end
      else
      begin
        for I := 0 to High(LToksR) do
          if not ContainsWfcToken(LToksL, String(LToksR[I])) then Inc(LAdded);
        for I := 0 to High(LToksL) do
          if not ContainsWfcToken(LToksR, String(LToksL[I])) then Inc(LAdded);
      end;
    end;
    Inc(Result.Provenance[LDim].WidenedTokenCount, LAdded);
    if LAdded > 0 then Result.Provenance[LDim].VocabularyWidened := True;
    Inc(Result.TotalWidenedTokens, LAdded);

    { Check explicit token constraints against actual union vocabulary AND
      any inherited whole-scope hard domains from ControlParent }
    LCurDomain := Copy(LUnion);
    LCtrlParent := APlan.Providers[LProvIdx].ControlParent;
    if LCtrlParent = 1 then
      LCtrlScopes := LRightDef.Providers[LProvIdx].Scopes
    else
      LCtrlScopes := LLeftDef.Providers[LProvIdx].Scopes;
    for I := 0 to High(LCtrlScopes) do
      if LCtrlScopes[I].HasDomain and (Length(LCtrlScopes[I].AllowedTokens) > 0) and
         (LCtrlScopes[I].StartTick = 0) then
      begin
        LNextDomain := IntersectWfcTokens(LCurDomain, LCtrlScopes[I].AllowedTokens);
        if Length(LNextDomain) > 0 then
          LCurDomain := LNextDomain;
      end;
    for I := 0 to High(APlan.Constraints) do
    begin
      LC := APlan.Constraints[I];
      if (LC.ProviderIndex >= 0) and (LC.ProviderIndex <> LProvIdx) then Continue;
      if (LC.ProviderIndex < 0) and (LC.Dimension <> LDim) then Continue;
      if Length(LC.AllowedTokens) = 0 then Continue;
      LNextDomain := IntersectWfcStrTokens(LCurDomain, LC.AllowedTokens);
      if Length(LNextDomain) = 0 then
      begin
        LConflict := Default(TMusicBlendConflict);
        LConflict.IsHardConflict := (LC.Mode = mbrmLock);
        LConflict.Dimension := LDim;
        LConflict.ProviderKey := LLeftDef.Providers[LProvIdx].Contract.Name;
        LConflict.LeftLabel := IfThen(LC.LabelText <> '', LC.LabelText, 'constraint-' + IntToStr(I));
        LConflict.RightLabel := LLeftDef.Providers[LProvIdx].Contract.Name + ' vocabulary';
        if LC.Mode = mbrmLock then
        begin
          LConflict.Reason := 'Hard lock "' + LConflict.LeftLabel +
            '" leaves 0 legal tokens in blended provider ' + LConflict.ProviderKey;
          LConflict.SuggestedRelaxation := 'Relax "' + LConflict.LeftLabel +
            '" to learned_preference or widen parent enrichment weight';
        end
        else
        begin
          LConflict.Reason := 'Soft preference "' + LConflict.LeftLabel +
            '" matches 0 tokens in blended provider ' + LConflict.ProviderKey +
            ' (valid WFC alternatives remain available)';
          LConflict.SuggestedRelaxation := 'Increase enrichment weight from the donating parent or ignore soft exception';
        end;
        N := Length(Result.Conflicts);
        SetLength(Result.Conflicts, N + 1);
        Result.Conflicts[N] := LConflict;
      end
      else if LC.Mode = mbrmLock then
        LCurDomain := LNextDomain;
    end;
  end;

  for K := 0 to High(Result.Conflicts) do
  begin
    if Result.Conflicts[K].IsHardConflict then
      Result.HasHardConflict := True
    else
      Result.HasSoftUncertainty := True;
  end;
  if not (J = 0) then ;
end;

function BlendInstrumentalStyles(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan; const ALabel: String;
  const AProgress: TWorkProgressCallback;
  const AAllowExplicitOverlap: Boolean): TSemanticStyle;
var
  LRecipe: TSemanticBlendRecipe;
  LAnalysis: TInstrumentalBlendAnalysis;
  LBase, LDerived: TSemanticStyle;
  LDef, LLeftDef, LRightDef: TSemanticStyleDefinition;
  LModelToks, LValidToks, LToksL, LToksR, LCoreToks, LSharedToks, LIntersect: TWfcModelTokens;
  LScope: TInstrumentalControlScope;
  LPrefIdx, LProvIdx, I, J, K, N, LBoost: Integer;
  LDim: TMusicBlendDimension;
  LProv: TMusicBlendDimensionProvenances;
  LDonorScale: Double;
  LC: TMusicBlendRelationshipConstraint;
  LNeedDerive, LFound: Boolean;
  LConflictMsg: String;
  LProvs: TIntegerDynArray;
begin
  if (ALeft = nil) or (ARight = nil) then
  begin
    raise EAudio.Create('Choose two saved instrumental styles to blend');
  end;
  { The primary constructor checks the actual inventory/role layout. Validate
    choices here without cloning every model/evidence row a second time. }
  ValidateMusicBlendPlan(APlan, Length(APlan.Providers), Length(APlan.Parts));

  if Length(APlan.Constraints) > 0 then
  begin
    LAnalysis := AnalyzeInstrumentalStyleBlend(ALeft, ARight, APlan, AProgress);
    if LAnalysis.HasHardConflict then
    begin
      LConflictMsg := '';
      for I := 0 to High(LAnalysis.Conflicts) do
        if LAnalysis.Conflicts[I].IsHardConflict then
        begin
          if LConflictMsg <> '' then LConflictMsg := LConflictMsg + '; ';
          LConflictMsg := LConflictMsg + LAnalysis.Conflicts[I].Reason;
        end;
      raise EAudio.Create('Conflicting blend relationship locks: ' + LConflictMsg);
    end;
  end;

  LRecipe := Default(TSemanticBlendRecipe);
  if AAllowExplicitOverlap then
    LRecipe.RepeatPolicy := srpAddExplicit
  else
    LRecipe.RepeatPolicy := srpMaximum;
  SetLength(LRecipe.Providers, Length(APlan.Providers));
  for I := 0 to High(APlan.Providers) do
  begin
    LRecipe.Providers[I] := APlan.Providers[I];
  end;
  LRecipe.Instrumental.Enabled := True;
  LRecipe.Instrumental.LabelText := ALabel;
  LRecipe.Instrumental.BaseParent := APlan.BaseParent;
  LRecipe.Instrumental.TempoMode := APlan.TempoMode;
  LRecipe.Instrumental.MasterParent := APlan.MasterParent;
  LRecipe.Instrumental.FormParent := APlan.FormParent;
  LRecipe.Instrumental.UnionPitchRanges := APlan.UnionPitchRanges;
  LRecipe.Instrumental.OverrideContextBinding := APlan.Context <> mbcKeepBase;
  if APlan.Context = mbcAllRoles then
  begin
    LRecipe.Instrumental.ContextBinding := icbAllRoles;
  end
  else
  begin
    LRecipe.Instrumental.ContextBinding := icbDrivenRole;
  end;
  SetLength(LRecipe.Instrumental.Parts, Length(APlan.Parts));
  for I := 0 to High(APlan.Parts) do
  begin
    LRecipe.Instrumental.Parts[I] := APlan.Parts[I];
  end;
  LBase := TSemanticStyle.CreateBlend(ALeft, ARight, LRecipe, nil, nil, AProgress);
  if (Length(APlan.Constraints) = 0) and (not APlan.HasDimensions) then
    Exit(LBase);

  { Apply independent dimensional enrichment scaling (donor-only vocabulary
    admission/weighting) and explicit preference weights or hard relationship
    locks through CreateDerived so models, source runs, and deduplicated
    ancestry remain frozen. }
  LNeedDerive := False;
  try
    LDef := LBase.CopyDefinition(AProgress);
    if APlan.HasDimensions then
    begin
      LProv := SummarizeMusicBlendDimensions(APlan);
      LLeftDef := ALeft.CopyDefinition(AProgress);
      LRightDef := ARight.CopyDefinition(AProgress);
      for LProvIdx := 0 to Min(High(LDef.Providers), High(APlan.Providers)) do
      begin
        if (APlan.Providers[LProvIdx].LeftWeight <= 0) or
           (APlan.Providers[LProvIdx].RightWeight <= 0) then
          Continue;
        if (LProvIdx > High(LLeftDef.Providers)) or (LProvIdx > High(LRightDef.Providers)) then
          Continue;
        LDim := DimForProviderIndex(LProvIdx);
        LDonorScale := LProv[LDim].DonorOnlyScale01;
        if LDonorScale >= 0.999 then Continue; { 100% enrichment: full donor-only parity }
        LToksL := ExtractModelTokens(LLeftDef.Providers[LProvIdx].ModelText);
        LToksR := ExtractModelTokens(LRightDef.Providers[LProvIdx].ModelText);
        LModelToks := ExtractModelTokens(LDef.Providers[LProvIdx].ModelText);
        LSharedToks := IntersectWfcTokens(IntersectWfcTokens(LToksL, LToksR), LModelToks);
        if (LDonorScale <= 1e-6) and (LProv[LDim].PrimaryParent = -1) then
        begin
          { Enrichment=0 on shared identity: whenever donor-only tokens exist, strictly
            enforce shared-core restriction OR report an explicit conflict naming the
            provider and exact cause (never silently fall back to admitting donor-only tokens!). }
          if Length(LSharedToks) < Length(LModelToks) then
          begin
            if Length(LSharedToks) = 0 then
              raise EAudio.CreateFmt(
                'Blend enrichment=0 conflict on provider "%s": parents share zero overlapping tokens (increase enrichment > 0 or choose overlapping parents)',
                [LDef.Providers[LProvIdx].Contract.Name]);
            if not ModelHasClosedTransitionInTokens(LDef.Providers[LProvIdx].ModelText, LSharedToks) then
              raise EAudio.CreateFmt(
                'Blend enrichment=0 conflict on provider "%s": shared tokens form no closed WFC transition cycle (increase enrichment > 0)',
                [LDef.Providers[LProvIdx].Contract.Name]);
            if Length(LDef.Providers[LProvIdx].Scopes) >= MaximumInstrumentalControlScopes then
              raise EAudio.CreateFmt(
                'Blend enrichment=0 conflict on provider "%s": control scope capacity exhausted (%d)',
                [LDef.Providers[LProvIdx].Contract.Name, MaximumInstrumentalControlScopes]);
            LScope := Default(TInstrumentalControlScope);
            LScope.TicksPerQuarter := Max(1, LDef.Providers[LProvIdx].Contract.TicksPerQuarter);
            LScope.StepTicks := Max(1, LDef.Providers[LProvIdx].Contract.TimeGrid.TicksPerCell);
            LScope.StartTick := 0;
            LScope.EndTick := 0; { style-wide unbounded scope across any rendered duration }
            LScope.Origin := 'blend_enrichment_core';
            LScope.HasDomain := True;
            LScope.AllowedTokens := Copy(LSharedToks);
            N := Length(LDef.Providers[LProvIdx].Scopes);
            SetLength(LDef.Providers[LProvIdx].Scopes, N + 1);
            LDef.Providers[LProvIdx].Scopes[N] := LScope;
            LNeedDerive := True;
          end;
        end
        else if LDonorScale > 1e-6 then
        begin
          { Intermediate enrichment (e.g. 50%): keep donor-only tokens legal while
            boosting core/shared tokens proportionally so donor-only choices remain
            strictly subordinate to primary/shared identity. }
          if LProv[LDim].PrimaryParent = 0 then
            LCoreToks := IntersectWfcTokens(LToksL, LModelToks)
          else if LProv[LDim].PrimaryParent = 1 then
            LCoreToks := IntersectWfcTokens(LToksR, LModelToks)
          else
            LCoreToks := LSharedToks;
          if (Length(LCoreToks) > 0) and (Length(LCoreToks) < Length(LModelToks)) then
          begin
            LBoost := Max(2, Min(MaximumLayerPreferenceMultiplier,
              Round(1.0 + (1.0 - LDonorScale) * 6.0)));
            for K := 0 to High(LCoreToks) do
            begin
              LFound := False;
              for LPrefIdx := 0 to High(LDef.Providers[LProvIdx].Preferences) do
                if LDef.Providers[LProvIdx].Preferences[LPrefIdx].Token = String(LCoreToks[K]) then
                begin
                  LDef.Providers[LProvIdx].Preferences[LPrefIdx].Multiplier :=
                    Min(MaximumLayerPreferenceMultiplier,
                      Max(LBoost, LDef.Providers[LProvIdx].Preferences[LPrefIdx].Multiplier));
                  LFound := True;
                  Break;
                end;
              if (not LFound) and (Length(LDef.Providers[LProvIdx].Preferences) < MaximumLayerPreferences) then
              begin
                N := Length(LDef.Providers[LProvIdx].Preferences);
                SetLength(LDef.Providers[LProvIdx].Preferences, N + 1);
                LDef.Providers[LProvIdx].Preferences[N] :=
                  MakeLayerTokenPreference(String(LCoreToks[K]), LBoost);
              end;
            end;
            LNeedDerive := True;
          end;
        end;
      end;
    end;
    for I := 0 to High(APlan.Constraints) do
    begin
      LC := APlan.Constraints[I];
      if LC.ProviderIndex >= 0 then
      begin
        SetLength(LProvs, 1);
        LProvs[0] := LC.ProviderIndex;
      end
      else
        LProvs := ProviderIndicesForDim(LC.Dimension, Length(LDef.Providers));
      for J := 0 to High(LProvs) do
      begin
        LProvIdx := LProvs[J];
        if (LProvIdx < 0) or (LProvIdx > High(LDef.Providers)) then Continue;
        if Length(LC.AllowedTokens) = 0 then Continue;
        LModelToks := ExtractModelTokens(LDef.Providers[LProvIdx].ModelText);
        LValidToks := IntersectWfcStrTokens(LModelToks, LC.AllowedTokens);
        if Length(LValidToks) = 0 then Continue;
        if LC.Mode = mbrmPreference then
        begin
          for K := 0 to High(LValidToks) do
          begin
            LFound := False;
            for LPrefIdx := 0 to High(LDef.Providers[LProvIdx].Preferences) do
              if LDef.Providers[LProvIdx].Preferences[LPrefIdx].Token = String(LValidToks[K]) then
              begin
                LDef.Providers[LProvIdx].Preferences[LPrefIdx].Multiplier :=
                  Min(MaximumLayerPreferenceMultiplier,
                    Max(2, LDef.Providers[LProvIdx].Preferences[LPrefIdx].Multiplier * 2));
                LFound := True;
                Break;
              end;
            if (not LFound) and (Length(LDef.Providers[LProvIdx].Preferences) < MaximumLayerPreferences) then
            begin
              N := Length(LDef.Providers[LProvIdx].Preferences);
              SetLength(LDef.Providers[LProvIdx].Preferences, N + 1);
              LDef.Providers[LProvIdx].Preferences[N] := MakeLayerTokenPreference(String(LValidToks[K]), 3);
            end;
          end;
          LNeedDerive := True;
        end
        else
        begin
          { Explicit hard lock: verify compatibility with inherited hard scopes
            and scope capacity; never drop a requested hard lock silently. }
          for K := 0 to High(LDef.Providers[LProvIdx].Scopes) do
            if LDef.Providers[LProvIdx].Scopes[K].HasDomain and
               (Length(LDef.Providers[LProvIdx].Scopes[K].AllowedTokens) > 0) and
               (LDef.Providers[LProvIdx].Scopes[K].StartTick = 0) then
            begin
              LIntersect := IntersectWfcTokens(LValidToks, LDef.Providers[LProvIdx].Scopes[K].AllowedTokens);
              if Length(LIntersect) = 0 then
                raise EAudio.Create('Conflicting inherited hard lock on provider ' +
                  LDef.Providers[LProvIdx].Contract.Name + ': "' +
                  IfThen(LC.LabelText <> '', LC.LabelText, 'constraint') + '" leaves 0 legal tokens');
            end;
          if Length(LDef.Providers[LProvIdx].Scopes) >= MaximumInstrumentalControlScopes then
            raise EAudio.Create('Hard blend lock exceeds control-scope capacity on provider ' +
              LDef.Providers[LProvIdx].Contract.Name + ' (limit ' +
              IntToStr(MaximumInstrumentalControlScopes) + ')');
          LScope := Default(TInstrumentalControlScope);
          LScope.TicksPerQuarter := Max(1, LDef.Providers[LProvIdx].Contract.TicksPerQuarter);
          LScope.StepTicks := Max(1, LDef.Providers[LProvIdx].Contract.TimeGrid.TicksPerCell);
          LScope.StartTick := 0;
          LScope.EndTick := 0; { style-wide unbounded hard lock across any rendered duration }
          LScope.Origin := IfThen(LC.Origin <> '', LC.Origin, 'blend_lock');
          LScope.HasDomain := True;
          LScope.AllowedTokens := Copy(LValidToks);
          N := Length(LDef.Providers[LProvIdx].Scopes);
          SetLength(LDef.Providers[LProvIdx].Scopes, N + 1);
          LDef.Providers[LProvIdx].Scopes[N] := LScope;
          LNeedDerive := True;
        end;
      end;
    end;
    if LNeedDerive then
    begin
      LDerived := TSemanticStyle.CreateDerived(LBase, LDef, nil, nil, AProgress);
      LBase.Free;
      Result := LDerived;
    end
    else
      Result := LBase;
  except
    LBase.Free;
    raise;
  end;
end;

end.
