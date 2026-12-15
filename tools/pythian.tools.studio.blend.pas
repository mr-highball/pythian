(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.blend;

{$mode delphi}{$H+}

interface

uses fpjson, pythian.music.blend;

const
  StudioBlendFormat = 'pythian.studio.blend.v1';
  StudioBlendSourceFormat = 'pythian.studio.blend-source.v1';
  StudioBlendProviders = 9;
  StudioBlendParts = 6;

{ Metadata-only native boundary. Actual graph/clock/constraint compatibility is
  checked by the primary semantic factory in the cancellable native job. }
function DecodeStudioBlend(const AValue: TJSONData): TMusicBlendPlan;
function EncodeStudioBlend(const APlan: TMusicBlendPlan; const ARightStyleId: String = ''): TJSONObject;
function EncodeMusicBlendAnalysisJSON(const AProv: TMusicBlendDimensionProvenances;
  const AConflicts: TMusicBlendConflicts; const ATotalWidened: Integer): TJSONObject;
function StudioBlendSource(const ALeft, ARight, ABlend: TJSONObject): TJSONObject;

implementation

uses SysUtils, pythian.audio, pythian.tools.studio.instrumental.config;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function Whole(const AObject: TJSONObject; const AKey: String;
  const AMaximum: Integer): Integer;
var
  LValue: TJSONData;
begin
  LValue := AObject.Find(AKey);
  Need((LValue <> nil) and (LValue.JSONType = jtNumber),
    'A blend needs a whole-number choice for ' + AKey);
  Need((LValue.AsFloat = LValue.AsInt64) and (LValue.AsInt64 >= 0) and
    (LValue.AsInt64 <= AMaximum), 'Blend choice is out of range: ' + AKey);
  Result := LValue.AsInteger;
end;

function Rows(const AObject: TJSONObject; const AKey: String;
  const ACount: Integer): TJSONArray;
var
  LValue: TJSONData;
begin
  LValue := AObject.Find(AKey);
  Need((LValue <> nil) and (LValue.JSONType = jtArray) and
    (TJSONArray(LValue).Count = ACount), 'Choose every blend ' + AKey);
  Result := TJSONArray(LValue);
end;

function DecodeTempoMode(const AObject: TJSONObject): TMusicBlendTempo;
var
  S: String;
begin
  Result := mbtBase;
  if AObject.Find('tempo_mode') = nil then Exit;
  Need(AObject.Find('tempo_mode').JSONType = jtString, 'Choose a blend tempo mode');
  S := LowerCase(Trim(AObject.Strings['tempo_mode']));
  if S = 'weighted' then Result := mbtWeighted
  else if S = 'a' then Result := mbtLeft
  else if S = 'b' then Result := mbtRight
  else Need(S = 'base', 'Choose weighted, a, b or base for the blend tempo');
end;

function DecodeBlendDimensions(const ADimsObj: TJSONObject): TMusicBlendDimensions;
var
  D: TMusicBlendDimension;
  LKey, LModeStr: String;
  LVal: TJSONData;
  LRow: TJSONObject;
  LP: Integer;
begin
  Result := DefaultMusicBlendDimensions(50, 50);
  for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
  begin
    LKey := MusicBlendDimensionName(D);
    LVal := ADimsObj.Find(LKey);
    if LVal = nil then Continue;
    Need(LVal.JSONType = jtObject, 'Dimension "' + LKey + '" must be an object');
    LRow := TJSONObject(LVal);
    if LRow.Find('identity_percent') <> nil then
      Result[D].IdentityPercent := Whole(LRow, 'identity_percent', 100);
    if LRow.Find('enrichment_percent') <> nil then
      Result[D].EnrichmentPercent := Whole(LRow, 'enrichment_percent', 100);
    if LRow.Find('lock_mode') <> nil then
    begin
      Need(LRow.Find('lock_mode').JSONType = jtString, 'Dimension lock_mode must be a string');
      LModeStr := LowerCase(Trim(LRow.Strings['lock_mode']));
      if (LModeStr = 'explicit_lock') or (LModeStr = 'lock') then
        Result[D].LockMode := mbrmLock
      else if (LModeStr = 'learned_preference') or (LModeStr = 'preference') or (LModeStr = 'prefer') then
        Result[D].LockMode := mbrmPreference
      else
        Need(False, 'Unsupported lock_mode for dimension ' + LKey);
    end;
    if LRow.Find('locked_parent') <> nil then
    begin
      Need(LRow.Find('locked_parent').JSONType = jtNumber, 'locked_parent must be -1, 0, or 1');
      LP := LRow.Integers['locked_parent'];
      Need((LP >= -1) and (LP <= 1), 'locked_parent must be -1, 0, or 1');
      Result[D].LockedParent := LP;
    end;
  end;
end;

function DecodeBlendConstraints(const AArr: TJSONArray): TMusicBlendRelationshipConstraints;
var
  I, J: Integer;
  LRow: TJSONObject;
  LDim: TMusicBlendDimension;
  LModeStr: String;
  LToks: TJSONArray;
begin
  Result := nil;
  Need(AArr.Count <= 64, 'Too many blend relationship constraints');
  SetLength(Result, AArr.Count);
  for I := 0 to AArr.Count - 1 do
  begin
    Need(AArr[I].JSONType = jtObject, 'Blend constraint row must be an object');
    LRow := AArr.Objects[I];
    Result[I] := Default(TMusicBlendRelationshipConstraint);
    Result[I].ProviderIndex := -1;
    Result[I].MinPitch := -1;
    Result[I].MaxPitch := -1;
    Need(TryParseMusicBlendDimension(LRow.Get('dimension', 'harmony'), LDim),
      'Unknown blend constraint dimension');
    Result[I].Dimension := LDim;
    if LRow.Find('provider_index') <> nil then
    begin
      Need(LRow.Find('provider_index').JSONType = jtNumber, 'provider_index must be an integer');
      Result[I].ProviderIndex := LRow.Integers['provider_index'];
      Need((Result[I].ProviderIndex >= -1) and (Result[I].ProviderIndex < StudioBlendProviders),
        'provider_index out of range');
    end;
    if LRow.Find('parent_side') <> nil then
      Result[I].ParentSide := Whole(LRow, 'parent_side', 1);
    LModeStr := LowerCase(Trim(LRow.Get('mode', 'learned_preference')));
    if (LModeStr = 'explicit_lock') or (LModeStr = 'lock') then
      Result[I].Mode := mbrmLock
    else if (LModeStr = 'learned_preference') or (LModeStr = 'preference') or (LModeStr = 'prefer') then
      Result[I].Mode := mbrmPreference
    else
      Need(False, 'Unsupported blend constraint mode');
    Result[I].LabelText := Trim(LRow.Get('label', ''));
    Result[I].Origin := Trim(LRow.Get('origin', 'operator'));
    if (LRow.Find('allowed_tokens') <> nil) and (LRow.Find('allowed_tokens').JSONType = jtArray) then
    begin
      LToks := LRow.Arrays['allowed_tokens'];
      Need(LToks.Count <= 256, 'Too many allowed tokens in blend constraint');
      SetLength(Result[I].AllowedTokens, LToks.Count);
      for J := 0 to LToks.Count - 1 do
      begin
        Need(LToks[J].JSONType = jtString, 'allowed_tokens entries must be strings');
        Result[I].AllowedTokens[J] := LToks.Strings[J];
      end;
    end;
    if LRow.Find('min_pitch') <> nil then
    begin
      Need(LRow.Find('min_pitch').JSONType = jtNumber, 'min_pitch must be an integer');
      Result[I].MinPitch := LRow.Integers['min_pitch'];
    end;
    if LRow.Find('max_pitch') <> nil then
    begin
      Need(LRow.Find('max_pitch').JSONType = jtNumber, 'max_pitch must be an integer');
      Result[I].MaxPitch := LRow.Integers['max_pitch'];
    end;
  end;
end;

function IsKnownStudioBlendKey(const AKey: String): Boolean;
begin
  Result := (AKey = 'format') or (AKey = 'right_style_id') or (AKey = 'base_parent') or
    (AKey = 'tempo_mode') or (AKey = 'master_parent') or (AKey = 'form_parent') or
    (AKey = 'context') or (AKey = 'union_pitch_ranges') or (AKey = 'providers') or
    (AKey = 'parts') or (AKey = 'dimensions') or (AKey = 'constraints');
end;

function DecodeStudioBlend(const AValue: TJSONData): TMusicBlendPlan;
var
  LObject: TJSONObject;
  LRows: TJSONArray;
  LRow: TJSONObject;
  LDims: TMusicBlendDimensions;
  LConstraints: TMusicBlendRelationshipConstraints;
  LTempoMode: TMusicBlendTempo;
  LContext: TMusicBlendContext;
  LHasDims, LHasExplicitMatrix: Boolean;
  I: Integer;
begin
  Result := Default(TMusicBlendPlan);
  Need((AValue <> nil) and (AValue.JSONType = jtObject), 'Blend settings must be an object');
  LObject := TJSONObject(AValue);
  Need(LObject.Get('format', '') = StudioBlendFormat, 'Unsupported blend settings');
  for I := 0 to LObject.Count - 1 do
    Need(IsKnownStudioBlendKey(LObject.Names[I]), 'Unsupported blend settings');
  Need((LObject.Find('right_style_id') <> nil) and
    (LObject.Find('right_style_id').JSONType = jtString), 'Choose style B');

  LHasDims := LObject.Find('dimensions') <> nil;
  LHasExplicitMatrix := (LObject.Find('providers') <> nil) or (LObject.Find('parts') <> nil);
  LConstraints := nil;
  if LObject.Find('constraints') <> nil then
  begin
    Need(LObject.Find('constraints').JSONType = jtArray, 'Blend constraints must be an array');
    LConstraints := DecodeBlendConstraints(LObject.Arrays['constraints']);
  end;

  if LHasDims and (not LHasExplicitMatrix) then
  begin
    Need(LObject.Find('dimensions').JSONType = jtObject, 'Blend dimensions must be an object');
    LDims := DecodeBlendDimensions(LObject.Objects['dimensions']);
    LTempoMode := DecodeTempoMode(LObject);
    if LObject.Find('tempo_mode') = nil then LTempoMode := mbtWeighted;
    LContext := mbcKeepBase;
    if LObject.Find('context') <> nil then
      LContext := TMusicBlendContext(Whole(LObject, 'context', Ord(High(TMusicBlendContext))));
    Result := BuildMusicBlendPlanFromDimensions(LDims, LTempoMode, LContext, LConstraints);
    if LObject.Find('base_parent') <> nil then Result.BaseParent := Whole(LObject, 'base_parent', 1);
    if LObject.Find('master_parent') <> nil then Result.MasterParent := Whole(LObject, 'master_parent', 1);
    if LObject.Find('form_parent') <> nil then Result.FormParent := Whole(LObject, 'form_parent', 1);
    if LObject.Find('union_pitch_ranges') <> nil then
    begin
      Need(LObject.Find('union_pitch_ranges').JSONType = jtBoolean, 'union_pitch_ranges must be boolean');
      Result.UnionPitchRanges := LObject.Booleans['union_pitch_ranges'];
    end;
    ValidateMusicBlendPlan(Result, StudioBlendProviders, StudioBlendParts);
    Exit;
  end;

  Need((LObject.Find('union_pitch_ranges') <> nil) and
    (LObject.Find('union_pitch_ranges').JSONType = jtBoolean), 'Choose whether to combine pitch ranges');
  Result.BaseParent := Whole(LObject, 'base_parent', 1);
  Result.TempoMode := DecodeTempoMode(LObject);
  Result.MasterParent := Whole(LObject, 'master_parent', 1);
  Result.FormParent := Whole(LObject, 'form_parent', 1);
  Result.Context := TMusicBlendContext(Whole(LObject, 'context', Ord(High(TMusicBlendContext))));
  Result.UnionPitchRanges := LObject.Booleans['union_pitch_ranges'];
  LRows := Rows(LObject, 'providers', StudioBlendProviders);
  SetLength(Result.Providers, StudioBlendProviders);
  for I := 0 to StudioBlendProviders - 1 do
  begin
    Need((LRows[I].JSONType = jtObject) and (TJSONObject(LRows[I]).Count = 3),
      'Every musical provider needs A/B weights and a rule parent');
    LRow := LRows.Objects[I];
    Result.Providers[I].LeftWeight := Whole(LRow, 'left_weight', MaximumMusicBlendWeight);
    Result.Providers[I].RightWeight := Whole(LRow, 'right_weight', MaximumMusicBlendWeight);
    Result.Providers[I].ControlParent := Whole(LRow, 'control_parent', 1);
  end;
  LRows := Rows(LObject, 'parts', StudioBlendParts);
  SetLength(Result.Parts, StudioBlendParts);
  for I := 0 to StudioBlendParts - 1 do
  begin
    Need((LRows[I].JSONType = jtObject) and (TJSONObject(LRows[I]).Count = 3),
      'Every part needs an instrument, effects and expression parent');
    LRow := LRows.Objects[I];
    Result.Parts[I].InstrumentParent := Whole(LRow, 'instrument_parent', 1);
    Result.Parts[I].EffectsParent := Whole(LRow, 'effects_parent', 1);
    Result.Parts[I].ExpressionParent := Whole(LRow, 'expression_parent', 1);
  end;
  if LHasDims then
  begin
    Need(LObject.Find('dimensions').JSONType = jtObject, 'Blend dimensions must be an object');
    Result.HasDimensions := True;
    Result.Dimensions := DecodeBlendDimensions(LObject.Objects['dimensions']);
  end;
  Result.Constraints := LConstraints;
  ValidateMusicBlendPlan(Result, StudioBlendProviders, StudioBlendParts);
end;

function EncodeStudioBlend(const APlan: TMusicBlendPlan; const ARightStyleId: String): TJSONObject;
var
  LProvs, LParts, LCons, LToks: TJSONArray;
  LDimsObj, LDimRow, LConsRow: TJSONObject;
  D: TMusicBlendDimension;
  I, J: Integer;
  LTempoStr: String;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('format', StudioBlendFormat);
    if ARightStyleId <> '' then Result.Add('right_style_id', ARightStyleId);
    Result.Add('base_parent', APlan.BaseParent);
    case APlan.TempoMode of
      mbtWeighted: LTempoStr := 'weighted';
      mbtLeft: LTempoStr := 'a';
      mbtRight: LTempoStr := 'b';
    else
      LTempoStr := 'base';
    end;
    Result.Add('tempo_mode', LTempoStr);
    Result.Add('master_parent', APlan.MasterParent);
    Result.Add('form_parent', APlan.FormParent);
    Result.Add('context', Ord(APlan.Context));
    Result.Add('union_pitch_ranges', APlan.UnionPitchRanges);

    LProvs := TJSONArray.Create;
    for I := 0 to High(APlan.Providers) do
      LProvs.Add(TJSONObject.Create([
        'left_weight', APlan.Providers[I].LeftWeight,
        'right_weight', APlan.Providers[I].RightWeight,
        'control_parent', APlan.Providers[I].ControlParent]));
    Result.Add('providers', LProvs);

    LParts := TJSONArray.Create;
    for I := 0 to High(APlan.Parts) do
      LParts.Add(TJSONObject.Create([
        'instrument_parent', APlan.Parts[I].InstrumentParent,
        'effects_parent', APlan.Parts[I].EffectsParent,
        'expression_parent', APlan.Parts[I].ExpressionParent]));
    Result.Add('parts', LParts);

    if APlan.HasDimensions then
    begin
      LDimsObj := TJSONObject.Create;
      for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
      begin
        LDimRow := TJSONObject.Create([
          'identity_percent', APlan.Dimensions[D].IdentityPercent,
          'enrichment_percent', APlan.Dimensions[D].EnrichmentPercent,
          'lock_mode', MusicBlendRelationshipModeName(APlan.Dimensions[D].LockMode),
          'locked_parent', APlan.Dimensions[D].LockedParent]);
        LDimsObj.Add(MusicBlendDimensionName(D), LDimRow);
      end;
      Result.Add('dimensions', LDimsObj);
    end;

    if Length(APlan.Constraints) > 0 then
    begin
      LCons := TJSONArray.Create;
      for I := 0 to High(APlan.Constraints) do
      begin
        LConsRow := TJSONObject.Create([
          'dimension', MusicBlendDimensionName(APlan.Constraints[I].Dimension),
          'provider_index', APlan.Constraints[I].ProviderIndex,
          'parent_side', APlan.Constraints[I].ParentSide,
          'mode', MusicBlendRelationshipModeName(APlan.Constraints[I].Mode),
          'label', APlan.Constraints[I].LabelText,
          'origin', APlan.Constraints[I].Origin]);
        if APlan.Constraints[I].MinPitch >= 0 then
          LConsRow.Add('min_pitch', APlan.Constraints[I].MinPitch);
        if APlan.Constraints[I].MaxPitch >= 0 then
          LConsRow.Add('max_pitch', APlan.Constraints[I].MaxPitch);
        if Length(APlan.Constraints[I].AllowedTokens) > 0 then
        begin
          LToks := TJSONArray.Create;
          for J := 0 to High(APlan.Constraints[I].AllowedTokens) do
            LToks.Add(APlan.Constraints[I].AllowedTokens[J]);
          LConsRow.Add('allowed_tokens', LToks);
        end;
        LCons.Add(LConsRow);
      end;
      Result.Add('constraints', LCons);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function EncodeMusicBlendAnalysisJSON(const AProv: TMusicBlendDimensionProvenances;
  const AConflicts: TMusicBlendConflicts; const ATotalWidened: Integer): TJSONObject;
var
  LDimsArr, LConfArr: TJSONArray;
  D: TMusicBlendDimension;
  I: Integer;
  LHasHard, LHasSoft: Boolean;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('format', 'pythian.studio.blend.analysis.v1');
    LHasHard := False;
    LHasSoft := False;
    LDimsArr := TJSONArray.Create;
    for D := Low(TMusicBlendDimension) to High(TMusicBlendDimension) do
      LDimsArr.Add(TJSONObject.Create([
        'dimension', MusicBlendDimensionName(D),
        'identity_percent', AProv[D].IdentityPercent,
        'enrichment_percent', AProv[D].EnrichmentPercent,
        'donor_only_scale_01', Round(AProv[D].DonorOnlyScale01 * 1000.0) / 1000.0,
        'left_weight', AProv[D].LeftWeight,
        'right_weight', AProv[D].RightWeight,
        'primary_parent', AProv[D].PrimaryParent,
        'enrichment_parent', AProv[D].EnrichmentParent,
        'contribution_role', MusicBlendContributionRoleName(AProv[D].Role),
        'lock_mode', MusicBlendRelationshipModeName(AProv[D].LockMode),
        'locked_parent', AProv[D].LockedParent,
        'vocabulary_widened', AProv[D].VocabularyWidened,
        'left_token_count', AProv[D].LeftTokenCount,
        'right_token_count', AProv[D].RightTokenCount,
        'child_token_count', AProv[D].ChildTokenCount,
        'widened_token_count', AProv[D].WidenedTokenCount]));
    Result.Add('dimension_provenance', LDimsArr);

    LConfArr := TJSONArray.Create;
    for I := 0 to High(AConflicts) do
    begin
      if AConflicts[I].IsHardConflict then LHasHard := True
      else LHasSoft := True;
      LConfArr.Add(TJSONObject.Create([
        'is_hard_conflict', AConflicts[I].IsHardConflict,
        'dimension', MusicBlendDimensionName(AConflicts[I].Dimension),
        'provider_key', AConflicts[I].ProviderKey,
        'left_label', AConflicts[I].LeftLabel,
        'right_label', AConflicts[I].RightLabel,
        'reason', AConflicts[I].Reason,
        'suggested_relaxation', AConflicts[I].SuggestedRelaxation]));
    end;
    Result.Add('conflicts', LConfArr);
    Result.Add('has_hard_conflict', LHasHard);
    Result.Add('has_soft_uncertainty', LHasSoft);
    Result.Add('total_widened_tokens', ATotalWidened);
  except
    Result.Free;
    raise;
  end;
end;

function StudioBlendSource(const ALeft, ARight, ABlend: TJSONObject): TJSONObject;
var
  LPlan: TMusicBlendPlan;
  LParents: array[0..1] of TJSONObject;
  LLeftRate, LRightRate: Integer;
  LLeftTail, LRightTail: Int64;
begin
  LPlan := DecodeStudioBlend(ABlend);
  LParents[0] := ALeft;
  LParents[1] := ARight;
  LLeftRate := ALeft.Integers['sample_rate'];
  LRightRate := ARight.Integers['sample_rate'];
  Need((LLeftRate = LRightRate) or
    (IsSupportedStudioInstrumentalRate(LLeftRate) and
     IsSupportedStudioInstrumentalRate(LRightRate)),
    'Blend parents need the same sound sample clock');
  Result := TJSONObject(LParents[LPlan.BaseParent].Clone);
  try
    Result.Strings['format'] := StudioBlendSourceFormat;
    Result.Strings['id'] := '';
    Result.Strings['kind'] := 'blend';
    Result.Strings['name'] := ALeft.Strings['name'] + ' + ' + ARight.Strings['name'];
    Result.Strings['left_style_id'] := ALeft.Strings['id'];
    Result.Booleans['has_form'] := LParents[LPlan.FormParent].Booleans['has_form'];
    if IsSupportedStudioInstrumentalRate(LLeftRate) and
       IsSupportedStudioInstrumentalRate(LRightRate) then
    begin
      LLeftTail := ScaleStudioFrames(ALeft.Int64s['tail_frames'], LLeftRate, StudioInstrumentalRate);
      LRightTail := ScaleStudioFrames(ARight.Int64s['tail_frames'], LRightRate, StudioInstrumentalRate);
      Result.Integers['sample_rate'] := StudioInstrumentalRate;
      Result.Int64s['tail_frames'] := MusicBlendSoundTailFrames(LPlan.BaseParent,
        LPlan.MasterParent, LPlan.Parts, LLeftTail, LRightTail);
    end
    else
      Result.Int64s['tail_frames'] := MusicBlendSoundTailFrames(LPlan.BaseParent,
        LPlan.MasterParent, LPlan.Parts, ALeft.Int64s['tail_frames'], ARight.Int64s['tail_frames']);
    Result.Add('blend', ABlend.Clone);
    Result.Add('parents', TJSONArray.Create([ALeft.Clone, ARight.Clone]));
  except
    Result.Free;
    raise;
  end;
end;

end.
