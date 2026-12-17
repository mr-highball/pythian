(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.instrumental.settings;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.music.controls, pythian.music.directions;

const
  StudioInstrumentalMaximumCells = 256;

type
  TStudioPassageEdit = record
    StartFrame: Int64;
    EndFrame: Int64;
    Parts: array of Boolean;
    Harmony: Boolean;
    Rhythm: Boolean;
    Tonic: Integer;
    TonicBias: Integer;
    Controls: TMusicalPartControls;
    Seed: Integer;
  end;

{ one native JSON boundary for saved experiment settings and jobs.
  No WFC/model construction, source access or inference occurs here. }
procedure ValidateStudioInstrumentalConfig(const AConfig: TJSONObject);
procedure ValidateStudioMultiGraphOverrides(const AObj: TJSONObject);
function StudioRawOscillator(const AName: String): Boolean;
procedure ValidateStudioInstrumentNames(const ANames: TJSONArray);
function StudioCompositionDirections(const ASettings, ARequest: TJSONObject): TCompositionDirections;
function DecodeCompositionDirections(const AGraph: TJSONObject): TCompositionDirections;
function DecodeStudioMusicalControls(const AControls: TJSONObject): TMusicalPartControls;
function DecodeStudioPassageEdit(const AEdit: TJSONObject;
  const AMusicFrames: Int64): TStudioPassageEdit;
function CanonicalStudioInstrumentalConfig(const AConfig: TJSONObject): TJSONObject;

implementation

uses SysUtils, Math, pythian.audio, pythian.music.form, pythian.music.decisions,
  pythian.acoustic.profile, pythian.percussion,
  pythian.instrument.recipe, pythian.instrument.catalog,
  pythian.tools.studio.form, pythian.tools.studio.sounds,
  pythian.tools.studio.instrumental.config;
procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then raise EAudio.Create(AMessage);
end;

function Number(const AConfig: TJSONObject; const AName: String;
  const AMinimum, AMaximum: Integer): Integer;
var LValue: TJSONData;
begin
  LValue := AConfig.Find(AName);
  Need((LValue <> nil) and (LValue.JSONType = jtNumber),
    'Instrumental setting requires a whole number: ' + AName);
  Need((LValue.AsFloat = LValue.AsInt64) and (LValue.AsInt64 >= AMinimum) and
    (LValue.AsInt64 <= AMaximum), 'Instrumental setting is out of range: ' + AName);
  Result := LValue.AsInteger;
end;

function Number64(const AConfig: TJSONObject; const AName: String;
  const AMinimum, AMaximum: Int64): Int64;
var LValue: TJSONData;
begin
  LValue := AConfig.Find(AName);
  Need((LValue <> nil) and (LValue.JSONType = jtNumber),
    'Instrumental setting requires a whole number: ' + AName);
  Need((LValue.AsFloat = LValue.AsInt64) and (LValue.AsInt64 >= AMinimum) and
    (LValue.AsInt64 <= AMaximum), 'Instrumental setting is out of range: ' + AName);
  Result := LValue.AsInt64;
end;

function DecodeStudioPassageEdit(const AEdit: TJSONObject;
  const AMusicFrames: Int64): TStudioPassageEdit;
var
  I, J, LPartIdx, LGlobalAct: Integer;
  LAny, LIsCanonicalControls: Boolean;
  LCtrlObj, LRowObj: TJSONObject;
  LPartsArr: TJSONArray;
  LVal: TJSONData;
  LKey: String;
begin
  Result := Default(TStudioPassageEdit);
  Need((AMusicFrames > 0) and (AMusicFrames <= High(Int64) div 4) and
    (AEdit <> nil) and (AEdit.Count >= 6) and (AEdit.Count <= 12),
    'Note changes need a saved track and explicit choices');
  for I := 0 to AEdit.Count - 1 do
    Need(Pos('|' + AEdit.Names[I] + '|',
      '|start_frame|end_frame|parts|harmony|rhythm|tonic|controls|seed|wfc_script|wfc_script_display|wfc_directives|resolved_spans|') > 0,
      'Unsupported note change');
  Result.StartFrame := Number64(AEdit, 'start_frame', 0, AMusicFrames - 1);
  Result.EndFrame := Number64(AEdit, 'end_frame', 1, AMusicFrames);
  Need(Result.EndFrame > Result.StartFrame, 'End must follow Start');
  Need((AEdit.Find('parts') <> nil) and (AEdit.Find('parts').JSONType = jtArray) and
    (AEdit.Arrays['parts'].Count = 6), 'Choose the parts to change');
  Need((AEdit.Find('harmony') <> nil) and (AEdit.Find('harmony').JSONType = jtBoolean) and
    (AEdit.Find('rhythm') <> nil) and (AEdit.Find('rhythm').JSONType = jtBoolean),
    'Chord and rhythm choices must be explicit');
  Result.Harmony := AEdit.Booleans['harmony'];
  Result.Rhythm := AEdit.Booleans['rhythm'];
  if (AEdit.Find('tonic') <> nil) and (AEdit.Find('tonic').JSONType <> jtNull) then
    Result.Tonic := Number(AEdit, 'tonic', 0, 11)
  else
    Result.Tonic := 0;
  Result.Seed := Number(AEdit, 'seed', 0, High(Integer));

  SetLength(Result.Controls, 3);
  for I := 0 to 2 do
    Result.Controls[I] := DefaultMusicalPartControl;
  Result.TonicBias := 0;

  LVal := AEdit.Find('controls');
  if (LVal <> nil) and (LVal.JSONType <> jtNull) then
  begin
    Need(LVal.JSONType = jtObject, 'Note controls must be an object');
    LCtrlObj := TJSONObject(LVal);
    LIsCanonicalControls := (LCtrlObj.Count = 3) and
      (LCtrlObj.Find('guide') <> nil) and
      (LCtrlObj.Find('tonic_bias') <> nil) and
      (LCtrlObj.Find('parts') <> nil) and
      (LCtrlObj.Find('parts').JSONType = jtArray) and
      (LCtrlObj.Arrays['parts'].Count = 3) and
      (LCtrlObj.Arrays['parts'][0].JSONType = jtObject) and
      (LCtrlObj.Arrays['parts'].Objects[0].Find('minimum_pitch') <> nil);
    if LIsCanonicalControls then
    begin
      Result.Controls := DecodeStudioMusicalControls(LCtrlObj);
      Need(not LCtrlObj.Booleans['guide'],
        'Retained note changes use the saved models, without an authored guide');
      Result.TonicBias := LCtrlObj.Integers['tonic_bias'];
    end
    else
    begin
      (* Flexible / MCP compact controls format:
         guide (false), tonic_bias (-100..100), activity_bias (-100..100),
         parts: list of part (0..2), min_pitch/minimum_pitch, max_pitch/maximum_pitch,
         activity_bias, velocity_percent, gate_percent *)
      for I := 0 to LCtrlObj.Count - 1 do
        Need(Pos('|' + LCtrlObj.Names[I] + '|', '|guide|tonic_bias|activity_bias|parts|') > 0,
          'Unsupported note control: ' + LCtrlObj.Names[I]);
      if (LCtrlObj.Find('guide') <> nil) and (LCtrlObj.Find('guide').JSONType <> jtNull) then
      begin
        Need(LCtrlObj.Find('guide').JSONType = jtBoolean, 'Guide control must be Boolean');
        Need(not LCtrlObj.Booleans['guide'],
          'Retained note changes use the saved models, without an authored guide');
      end;
      if (LCtrlObj.Find('tonic_bias') <> nil) and (LCtrlObj.Find('tonic_bias').JSONType <> jtNull) then
        Result.TonicBias := Number(LCtrlObj, 'tonic_bias', -100, 100);
      LGlobalAct := 0;
      if (LCtrlObj.Find('activity_bias') <> nil) and (LCtrlObj.Find('activity_bias').JSONType <> jtNull) then
        LGlobalAct := Number(LCtrlObj, 'activity_bias', -100, 100);
      if LGlobalAct <> 0 then
        for I := 0 to 2 do
          Result.Controls[I].ActivityBias := LGlobalAct;
      if (LCtrlObj.Find('parts') <> nil) and (LCtrlObj.Find('parts').JSONType <> jtNull) then
      begin
        Need(LCtrlObj.Find('parts').JSONType = jtArray, 'Part controls must be a list');
        LPartsArr := LCtrlObj.Arrays['parts'];
        Need(LPartsArr.Count <= 3, 'Part controls cannot exceed three pitched roles');
        for I := 0 to LPartsArr.Count - 1 do
        begin
          Need(LPartsArr[I].JSONType = jtObject, 'Part control must be an object');
          LRowObj := LPartsArr.Objects[I];
          for J := 0 to LRowObj.Count - 1 do
          begin
            LKey := LRowObj.Names[J];
            Need(Pos('|' + LKey + '|',
              '|part|minimum_pitch|maximum_pitch|min_pitch|max_pitch|activity_bias|velocity_percent|gate_percent|') > 0,
              'Unsupported part control: ' + LKey);
          end;
          if (LRowObj.Find('part') <> nil) and (LRowObj.Find('part').JSONType <> jtNull) then
            LPartIdx := Number(LRowObj, 'part', 0, 2)
          else
            LPartIdx := I;
          if (LRowObj.Find('minimum_pitch') <> nil) and (LRowObj.Find('minimum_pitch').JSONType <> jtNull) then
            Result.Controls[LPartIdx].MinimumPitch := Number(LRowObj, 'minimum_pitch', 0, 127)
          else if (LRowObj.Find('min_pitch') <> nil) and (LRowObj.Find('min_pitch').JSONType <> jtNull) then
            Result.Controls[LPartIdx].MinimumPitch := Number(LRowObj, 'min_pitch', 0, 127);
          if (LRowObj.Find('maximum_pitch') <> nil) and (LRowObj.Find('maximum_pitch').JSONType <> jtNull) then
            Result.Controls[LPartIdx].MaximumPitch := Number(LRowObj, 'maximum_pitch', 0, 127)
          else if (LRowObj.Find('max_pitch') <> nil) and (LRowObj.Find('max_pitch').JSONType <> jtNull) then
            Result.Controls[LPartIdx].MaximumPitch := Number(LRowObj, 'max_pitch', 0, 127);
          Need(Result.Controls[LPartIdx].MinimumPitch <= Result.Controls[LPartIdx].MaximumPitch,
            'Minimum pitch cannot exceed maximum pitch');
          if (LRowObj.Find('activity_bias') <> nil) and (LRowObj.Find('activity_bias').JSONType <> jtNull) then
            Result.Controls[LPartIdx].ActivityBias := Number(LRowObj, 'activity_bias', -100, 100);
          if (LRowObj.Find('velocity_percent') <> nil) and (LRowObj.Find('velocity_percent').JSONType <> jtNull) then
            Result.Controls[LPartIdx].Expression.VelocityPercent := Number(LRowObj, 'velocity_percent', 25, 200);
          if (LRowObj.Find('gate_percent') <> nil) and (LRowObj.Find('gate_percent').JSONType <> jtNull) then
            Result.Controls[LPartIdx].Expression.GatePercent := Number(LRowObj, 'gate_percent', 25, 100);
        end;
      end;
    end;
  end;

  Need(Result.Harmony or (Result.TonicBias = 0), 'Allow chord changes before choosing a chord preference');
  SetLength(Result.Parts, 6);
  LAny := Result.Harmony or Result.Rhythm;
  for I := 0 to 5 do
  begin
    Need(AEdit.Arrays['parts'][I].JSONType = jtBoolean, 'Part selections must be Boolean');
    Result.Parts[I] := AEdit.Arrays['parts'].Booleans[I];
    LAny := LAny or Result.Parts[I];
    if I >= 3 then Continue;
    Need(Result.Parts[I] or ((Result.Controls[I].MinimumPitch = 0) and
      (Result.Controls[I].MaximumPitch = 127)), 'Select a part before setting its pitch range');
    Need(Result.Rhythm or Result.Parts[I] or (Result.Controls[I].ActivityBias = 0),
      'Select a part or allow rhythm changes before setting activity');
    Need((Result.Controls[I].Expression.VelocityPercent = 100) and
      (Result.Controls[I].Expression.GatePercent = 100), 'Note changes keep the performed expression');
  end;
  Need(LAny, 'Choose at least one part to change');
end;

function StudioRawOscillator(const AName: String): Boolean;
begin
  Result := (AName = 'sine') or (AName = 'triangle') or (AName = 'square') or (AName = 'saw');
end;

procedure ValidateStudioInstrumentNames(const ANames: TJSONArray);
var
  I, J: Integer;
  LCatalog: TInstrumentRecipes;
  LOk: Boolean;
begin
  Need((ANames <> nil) and (ANames.Count = 3), 'Choose three pitched instruments');
  LCatalog := BuiltInInstrumentRecipes;
  for I := 0 to 2 do
  begin
    Need(ANames[I].JSONType = jtString, 'Instrument name must be text');
    LOk := (ANames.Strings[I] = 'auto') or StudioRawOscillator(ANames.Strings[I]);
    if not LOk then
      for J := 0 to High(LCatalog) do
        if LCatalog[J].Id = ANames.Strings[I] then
        begin
          LOk := True;
          Break;
        end;
    Need(LOk, 'Choose a supported instrument sound');
  end;
end;

function StudioCompositionDirections(const ASettings, ARequest: TJSONObject): TCompositionDirections;
begin
  if (ARequest.Find('multi_graph') <> nil) and
     (ARequest.Objects['multi_graph'].Find('directions') <> nil) then
    Result := DecodeCompositionDirections(ARequest.Objects['multi_graph'])
  else if ASettings.Find('multi_graph') <> nil then
    Result := DecodeCompositionDirections(ASettings.Objects['multi_graph'])
  else
    Result := Default(TCompositionDirections);
end;

function DecodeCompositionDirections(const AGraph: TJSONObject): TCompositionDirections;
var
  LObj, LRelObj: TJSONObject;
  LRelArr: TJSONArray;
  LKey, LError, LKindStr, LStrengthStr: String;
  I, J, LIdx: Integer;
  LRelDir: TRelationshipDirective;
  LStrParsed: TWfcConstraintStrength;
begin
  Result := Default(TCompositionDirections);
  if (AGraph = nil) or (AGraph.Find('directions') = nil) then Exit;
  Need(AGraph.Find('directions').JSONType = jtObject, 'directions must be an object');
  LObj := AGraph.Objects['directions'];
  Result := DefaultCompositionDirections;
  Need(Number(LObj, 'version', 1, 1) = 1, 'Unsupported directions version');
  if LObj.Find('opening') <> nil then
  begin
    Need(LObj.Find('opening').JSONType = jtBoolean, 'opening must be boolean');
    Result.Enabled := LObj.Booleans['opening'];
  end;
  for I := 0 to LObj.Count - 1 do
  begin
    LKey := LObj.Names[I];
    if (LKey = 'version') or (LKey = 'opening') then Continue;
    if LKey = 'replies' then
    begin
      Need(LObj.Items[I].JSONType = jtString, 'replies must be a mode');
      if LObj.Strings[LKey] = 'auto' then Result.Replies := rmExplore
      else if LObj.Strings[LKey] = 'single' then Result.Replies := rmSingle
      else if LObj.Strings[LKey] = 'through' then Result.Replies := rmThrough
      else Need(False, 'replies must be auto, single or through');
      Continue;
    end;
    if LKey = 'disable_relationship_bridge' then
    begin
      Need(LObj.Items[I].JSONType = jtBoolean, 'disable_relationship_bridge must be boolean');
      Result.DisableRelationshipBridge := LObj.Booleans[LKey];
      Continue;
    end;
    if LKey = 'behavior_bundle' then
    begin
      Need(LObj.Items[I].JSONType = jtString, 'behavior_bundle must be text');
      Result.BehaviorBundleText := LObj.Strings[LKey];
      Continue;
    end;
    if LKey = 'relationship_directives' then
    begin
      Need(LObj.Items[I].JSONType = jtArray, 'relationship_directives must be an array');
      LRelArr := TJSONArray(LObj.Items[I]);
      for J := 0 to LRelArr.Count - 1 do
      begin
        Need(LRelArr.Items[J].JSONType = jtObject, 'relationship_directives entry must be an object');
        LRelObj := TJSONObject(LRelArr.Items[J]);
        LRelDir := Default(TRelationshipDirective);
        LRelDir.PhraseIndex := -1;
        LRelDir.StartBar := -1;
        LRelDir.EndBar := -1;
        LRelDir.PreAnswerRestSteps := 1;
        LRelDir.Weight := 4;
        LKindStr := LowerCase(Trim(LRelObj.Get('kind', 'answer_return')));
        if (LKindStr = 'rest_before_answer') then
          LRelDir.Kind := rdkRestBeforeAnswer
        else
          LRelDir.Kind := rdkAnswerReturn;
        LStrengthStr := LowerCase(Trim(LRelObj.Get('strength', 'prefer')));
        Need(TryParseWfcConstraintStrength(LStrengthStr, LStrParsed),
          'Invalid relationship_directives strength: ' + LStrengthStr);
        LRelDir.Strength := LStrParsed;
        LRelDir.RelationId := Trim(LRelObj.Get('relation_id', ''));
        LRelDir.RoleName := LowerCase(Trim(LRelObj.Get('role', 'lead')));
        LRelDir.PhraseIndex := LRelObj.Get('phrase_index', -1);
        LRelDir.StartBar := LRelObj.Get('start_bar', -1);
        LRelDir.EndBar := LRelObj.Get('end_bar', -1);
        LRelDir.PreAnswerRestSteps := Max(1, Min(4, LRelObj.Get('steps', 1)));
        LRelDir.Weight := Max(1, Min(64, LRelObj.Get('weight', 4)));
        LRelDir.Origin := Trim(LRelObj.Get('origin', 'operator'));
        LRelDir.LabelText := Trim(LRelObj.Get('label', ''));
        LIdx := Length(Result.RelationshipDirectives);
        SetLength(Result.RelationshipDirectives, LIdx + 1);
        Result.RelationshipDirectives[LIdx] := LRelDir;
      end;
      Continue;
    end;
    Need(Result.Enabled, 'Opening directions conflict with opening disabled');
    if LKey = 'source_id' then
    begin
      Need((LObj.Items[I].JSONType = jtString) and (Length(LObj.Items[I].AsString) <= 128),
        'Invalid guitar source id');
      Result.GuitarFocus.SourceId := LObj.Items[I].AsString;
    end
    else if LKey = 'focus_start_ms' then
      Result.GuitarFocus.StartMs := Number(LObj, LKey, 0, High(Integer))
    else if LKey = 'focus_end_ms' then
      Result.GuitarFocus.EndMs := Number(LObj, LKey, 0, High(Integer))
    else if LKey = 'return_bar' then
      Result.ReturnBar := Number(LObj, LKey, -1, High(Integer))
    else if LKey = 'phrase_end_step' then
      Result.PhraseEndStep := Number(LObj, LKey, 0, 16)
    else if LKey = 'latest_eligible_step' then
      Result.LatestEligibleStep := Number(LObj, LKey, 0, 16)
    else if (LKey = 'prefer_bass_accents') or (LKey = 'wait_for_guitar') or
            (LKey = 'follow_contour') or (LKey = 'follow_breaks') or (LKey = 'follow_pairs') or
            (LKey = 'require_figure') or (LKey = 'develop_answer') or (LKey = 'require_breaks') then
    begin
      Need(LObj.Items[I].JSONType = jtBoolean, LKey + ' must be boolean');
      if LKey = 'prefer_bass_accents' then Result.PreferBassAccents := LObj.Booleans[LKey]
      else if LKey = 'follow_contour' then Result.FollowContour := LObj.Booleans[LKey]
      else if LKey = 'follow_breaks' then Result.FollowBreaks := LObj.Booleans[LKey]
      else if LKey = 'follow_pairs' then Result.FollowPairs := LObj.Booleans[LKey]
      else if LKey = 'require_breaks' then Result.RequireBreaks := LObj.Booleans[LKey]
      else if LKey = 'require_figure' then Result.RequireFigure := LObj.Booleans[LKey]
      else if LKey = 'develop_answer' then Result.DevelopAnswer := LObj.Booleans[LKey]
      else Result.WaitForGuitar := LObj.Booleans[LKey];
    end
    else Need(False, 'Unknown composition direction ' + LKey);
  end;
  LError := DirectionError(Result);
  Need(LError = '', LError);
end;

procedure ValidateStudioMultiGraphOverrides(const AObj: TJSONObject);
var
  I: Integer;
  LKey: String;
  LArr: TJSONArray;
  LRow, LAc, LBlendObj: TJSONObject;
  LFamily: TAcousticTimbreFamily;
  LPercKit: TPercussionCharacter;
  LKitStr: String;
  LJobId: String;
  LDirections: TCompositionDirections;
begin
  Need((AObj <> nil) and (AObj.JSONType = jtObject), 'Multi-graph overrides must be an object');
  for I := 0 to AObj.Count - 1 do
  begin
    LKey := AObj.Names[I];
    Need(Pos('|' + LKey + '|', '|directions|production_pins|phrase_pins|acoustic_overrides|style_blend|evolution_steps|percussion_kit|orchestration_mode|aux_percussion|adaptive_timbre_enabled|adaptive_timbre_pct|physical_strings|physical_quality|physical_drums|drum_rig|harmonic_clash_guard|disable_learned_groove|disable_learned_entries|match_phrase_backing|disable_learned_motifs|disable_dynamic_voices|pin_tempo_bpm|enabled_parts|vocal_mode|vocal_level_pct|vocal_muted|vocal_guide_instrument|expression_version|') > 0,
      'Unsupported multi-graph override key: ' + LKey);
  end;
  LDirections := DecodeCompositionDirections(AObj);
  if AObj.Find('vocal_mode') <> nil then
  begin
    Need(AObj.Find('vocal_mode').JSONType = jtString, 'vocal_mode must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['vocal_mode']));
    Need((LKitStr = '') or (LKitStr = 'include') or (LKitStr = 'remove') or (LKitStr = 'split'),
      'Unsupported vocal_mode: ' + AObj.Strings['vocal_mode']);
  end;
  if AObj.Find('vocal_level_pct') <> nil then
    Number(AObj, 'vocal_level_pct', 0, 150);
  if AObj.Find('vocal_muted') <> nil then
    Need(AObj.Find('vocal_muted').JSONType = jtBoolean, 'vocal_muted must be boolean');
  if AObj.Find('vocal_guide_instrument') <> nil then
  begin
    Need(AObj.Find('vocal_guide_instrument').JSONType = jtString, 'vocal_guide_instrument must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['vocal_guide_instrument']));
    Need((LKitStr = '') or (LKitStr = 'auto') or (LKitStr = 'vocal-guide-ooh') or
         (LKitStr = 'vocal-guide-aah') or (LKitStr = 'electric-piano') or (LKitStr = 'off'),
      'Unsupported vocal_guide_instrument: ' + AObj.Strings['vocal_guide_instrument']);
  end;
  if AObj.Find('physical_strings') <> nil then
    Need(AObj.Find('physical_strings').JSONType = jtBoolean,
      'physical_strings must be boolean');
  if AObj.Find('physical_quality') <> nil then
  begin
    Need(AObj.Find('physical_quality').JSONType = jtString, 'physical_quality must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['physical_quality']));
    Need((LKitStr = '') or (LKitStr = 'auto') or (LKitStr = 'draft') or
         (LKitStr = 'studio') or (LKitStr = 'luthiery'),
      'Unsupported physical_quality: ' + AObj.Strings['physical_quality']);
  end;
  if AObj.Find('harmonic_clash_guard') <> nil then
    Need(AObj.Find('harmonic_clash_guard').JSONType = jtBoolean, 'harmonic_clash_guard must be boolean');
  if AObj.Find('match_phrase_backing') <> nil then
    Need(AObj.Find('match_phrase_backing').JSONType = jtBoolean, 'match_phrase_backing must be boolean');
  if AObj.Find('disable_learned_entries') <> nil then
    Need(AObj.Find('disable_learned_entries').JSONType = jtBoolean, 'disable_learned_entries must be boolean');
  if AObj.Find('disable_learned_groove') <> nil then
    Need(AObj.Find('disable_learned_groove').JSONType = jtBoolean, 'disable_learned_groove must be boolean');
  if AObj.Find('disable_learned_motifs') <> nil then
    Need(AObj.Find('disable_learned_motifs').JSONType = jtBoolean, 'disable_learned_motifs must be boolean');
  if LDirections.DevelopAnswer then
    Need(not (AObj.Get('disable_learned_groove', False) or AObj.Get('disable_learned_motifs', False)),
      'A different answer needs Learned Groove and Learned Motifs');
  if LDirections.RequireFigure then
    Need(not (AObj.Get('disable_learned_groove', False) or AObj.Get('disable_learned_motifs', False)),
      'A required rhythm needs Learned Groove and Learned Motifs');
  if AObj.Find('disable_dynamic_voices') <> nil then
    Need(AObj.Find('disable_dynamic_voices').JSONType = jtBoolean, 'disable_dynamic_voices must be boolean');
  if AObj.Find('pin_tempo_bpm') <> nil then
    Number(AObj, 'pin_tempo_bpm', 40, 240);
  if AObj.Find('enabled_parts') <> nil then
  begin
    Need((AObj.Find('enabled_parts').JSONType = jtArray) and
         ((AObj.Arrays['enabled_parts'].Count = 6) or (AObj.Arrays['enabled_parts'].Count = 7)),
      'enabled_parts must be a 6- or 7-boolean array');
    for I := 0 to AObj.Arrays['enabled_parts'].Count - 1 do
      Need(AObj.Arrays['enabled_parts'][I].JSONType = jtBoolean,
        'enabled_parts items must be boolean');
  end;
  if AObj.Find('evolution_steps') <> nil then
    Number(AObj, 'evolution_steps', 0, 10);
  if AObj.Find('expression_version') <> nil then
    Number(AObj, 'expression_version', 0, 1);
  if AObj.Find('adaptive_timbre_enabled') <> nil then
    Need(AObj.Find('adaptive_timbre_enabled').JSONType = jtBoolean,
      'adaptive_timbre_enabled must be boolean');
  if AObj.Find('adaptive_timbre_pct') <> nil then
    Number(AObj, 'adaptive_timbre_pct', 0, 100);
  if AObj.Find('percussion_kit') <> nil then
  begin
    Need(AObj.Find('percussion_kit').JSONType = jtString, 'percussion_kit must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['percussion_kit']));
    Need((LKitStr = '') or (LKitStr = 'auto') or TryParsePercussionCharacter(LKitStr, LPercKit),
      'Unsupported percussion_kit: ' + AObj.Strings['percussion_kit']);
  end;
  if AObj.Find('orchestration_mode') <> nil then
  begin
    Need(AObj.Find('orchestration_mode').JSONType = jtString, 'orchestration_mode must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['orchestration_mode']));
    Need((LKitStr = '') or (LKitStr = 'auto') or (LKitStr = 'dynamic') or (LKitStr = 'lock_trio'),
      'Unsupported orchestration_mode: ' + AObj.Strings['orchestration_mode']);
  end;
  if AObj.Find('aux_percussion') <> nil then
  begin
    Need(AObj.Find('aux_percussion').JSONType = jtString, 'aux_percussion must be text');
    LKitStr := LowerCase(Trim(AObj.Strings['aux_percussion']));
    Need((LKitStr = '') or (LKitStr = 'auto') or
         (Pos('|' + LKitStr + '|', '|none|cowbell|clave|shaker|tambourine|hand_bell|woodblock|') > 0),
      'Unsupported aux_percussion: ' + AObj.Strings['aux_percussion']);
  end;
  if AObj.Find('production_pins') <> nil then
  begin
    Need(AObj.Find('production_pins').JSONType = jtArray, 'production_pins must be an array');
    LArr := AObj.Arrays['production_pins'];
    Need(LArr.Count <= 256, 'Too many production pins');
    for I := 0 to LArr.Count - 1 do
    begin
      Need(LArr[I].JSONType = jtObject, 'production_pins item must be an object');
      LRow := LArr.Objects[I];
      Number(LRow, 'bar', 0, 255);
      if LRow.Find('arc') <> nil then
        Need(LRow.Find('arc').JSONType = jtString, 'production pin arc must be text');
      if LRow.Find('texture') <> nil then
        Need(LRow.Find('texture').JSONType = jtString, 'production pin texture must be text');
      if LRow.Find('feel') <> nil then
        Need(LRow.Find('feel').JSONType = jtString, 'production pin feel must be text');
      if LRow.Find('fx') <> nil then
        Need(LRow.Find('fx').JSONType = jtString, 'production pin fx must be text');
      if LRow.Find('drum_phrase') <> nil then
        Need(LRow.Find('drum_phrase').JSONType = jtString, 'production pin drum_phrase must be text');
      if LRow.Find('groove_pattern') <> nil then
        Need(LRow.Find('groove_pattern').JSONType = jtString, 'production pin groove_pattern must be text');
      if LRow.Find('voicing_role') <> nil then
        Need(LRow.Find('voicing_role').JSONType = jtString, 'production pin voicing_role must be text');
      if LRow.Find('voicing') <> nil then
        Need(LRow.Find('voicing').JSONType = jtString, 'production pin voicing must be text');
      if LRow.Find('orch_bass') <> nil then
        Need(LRow.Find('orch_bass').JSONType = jtString, 'production pin orch_bass must be text');
      if LRow.Find('orch_harmony') <> nil then
        Need(LRow.Find('orch_harmony').JSONType = jtString, 'production pin orch_harmony must be text');
      if LRow.Find('orch_lead') <> nil then
        Need(LRow.Find('orch_lead').JSONType = jtString, 'production pin orch_lead must be text');
      if LRow.Find('orch_perc') <> nil then
        Need(LRow.Find('orch_perc').JSONType = jtString, 'production pin orch_perc must be text');
    end;
  end;
  if AObj.Find('phrase_pins') <> nil then
  begin
    Need(AObj.Find('phrase_pins').JSONType = jtArray, 'phrase_pins must be an array');
    LArr := AObj.Arrays['phrase_pins'];
    Need(LArr.Count <= 128, 'Too many phrase pins');
    for I := 0 to LArr.Count - 1 do
    begin
      Need(LArr[I].JSONType = jtObject, 'phrase_pins item must be an object');
      LRow := LArr.Objects[I];
      Number(LRow, 'phrase', 0, 127);
      if LRow.Find('role') <> nil then
        Need(LRow.Find('role').JSONType = jtString, 'phrase pin role must be text');
      if LRow.Find('density') <> nil then
        Need(LRow.Find('density').JSONType = jtString, 'phrase pin density must be text');
    end;
  end;
  if AObj.Find('acoustic_overrides') <> nil then
  begin
    Need(AObj.Find('acoustic_overrides').JSONType = jtObject, 'acoustic_overrides must be an object');
    LAc := AObj.Objects['acoustic_overrides'];
    for I := 0 to LAc.Count - 1 do
    begin
      LKey := LAc.Names[I];
      if LKey = 'timbre_family' then
      begin
        Need(LAc[LKey].JSONType = jtString, 'acoustic override timbre_family must be text');
        Need(TryParseAcousticTimbreFamily(LAc.Strings[LKey], LFamily),
          'Unsupported acoustic override timbre_family: ' + LAc.Strings[LKey]);
      end
      else
      begin
        Need(Pos('|' + LKey + '|',
          '|brightness|sub_weight|space_tail|stereo_width|grit|punch|sub_beat_drive|bass_pulse|pluckiness|guitar_fuzz|cymbal_wash|harmonic_purity|attack_softness|drum_presence|dynamic_range|swing_ratio|key_down_bloom|echo_strength|modulation_depth|mid_stereo_width|mid_space_tail|') > 0,
          'Unsupported acoustic override key: ' + LKey);
        Number(LAc, LKey, 0, 100);
      end;
    end;
  end;
  if AObj.Find('style_blend') <> nil then
  begin
    Need(AObj.Find('style_blend').JSONType = jtObject, 'style_blend must be an object');
    LBlendObj := AObj.Objects['style_blend'];
    for I := 0 to LBlendObj.Count - 1 do
    begin
      LKey := LBlendObj.Names[I];
      Need(Pos('|' + LKey + '|', '|apply_timbre|donors|') > 0,
        'Unsupported style_blend key: ' + LKey);
    end;
    if LBlendObj.Find('apply_timbre') <> nil then
      Need(LBlendObj.Find('apply_timbre').JSONType = jtBoolean, 'style_blend.apply_timbre must be boolean');
    Need((LBlendObj.Find('donors') <> nil) and (LBlendObj.Find('donors').JSONType = jtArray),
      'style_blend requires a donors array');
    LArr := LBlendObj.Arrays['donors'];
    Need((LArr.Count >= 1) and (LArr.Count <= 6), 'style_blend supports 1..6 style donors');
    for I := 0 to LArr.Count - 1 do
    begin
      Need(LArr[I].JSONType = jtObject, 'style_blend donor must be an object');
      LRow := LArr.Objects[I];
      Need((LRow.Find('job_id') <> nil) and (LRow.Find('job_id').JSONType = jtString),
        'style_blend donor requires job_id');
      LJobId := Trim(LRow.Strings['job_id']);
      Need((Length(LJobId) >= 4) and (Length(LJobId) <= 128) and
           (Pos('..', LJobId) = 0) and (Pos('/', LJobId) = 0) and (Pos('\', LJobId) = 0),
        'Invalid style_blend donor job_id');
      Number(LRow, 'weight', 1, 100);
    end;
  end;
end;

procedure ValidateStudioInstrumentalConfig(const AConfig: TJSONObject);
var LIndex, LMaximumCells: Integer; LValue: TJSONData; LForm: TMusicForm;
  LControls: TMusicalPartControls;
  LSoundDesign: TJSONObject;
begin
  Need((AConfig <> nil) and (AConfig.Count = 5 + Ord(AConfig.Find('mode') <> nil) +
    Ord(AConfig.Find('controls') <> nil) + Ord(AConfig.Find('form') <> nil) +
    Ord(AConfig.Find('sound_design') <> nil) + Ord(AConfig.Find('multi_graph') <> nil)),
    'Instrumental settings require tempo_bpm, tonic, cells, instruments and levels');
  for LIndex := 0 to AConfig.Count - 1 do
    Need(Pos('|' + AConfig.Names[LIndex] + '|',
      '|tempo_bpm|tonic|cells|instruments|levels|mode|controls|form|sound_design|multi_graph|') > 0, 'Unsupported instrumental setting');
  if AConfig.Find('multi_graph') <> nil then
  begin
    Need(AConfig.Find('multi_graph').JSONType = jtObject, 'multi_graph must be an object');
    ValidateStudioMultiGraphOverrides(AConfig.Objects['multi_graph']);
  end;
  if AConfig.Find('sound_design') <> nil then
  begin
    LSoundDesign := CanonicalStudioSoundDesign(AConfig.Find('sound_design'), StudioInstrumentalRate);
    LSoundDesign.Free;
  end;
  LMaximumCells := StudioInstrumentalMaximumCells;
  if AConfig.Find('form') <> nil then
  begin
    LForm := DecodeStudioForm(AConfig.Find('form'));
    LMaximumCells := MaximumMusicFormPhrases * MaximumMusicDecisionCells;
    Need(Number(AConfig, 'cells', 1, LMaximumCells) = StudioFormCells(LForm),
      'Track length must equal the sections in its structure');
  end;
  if AConfig.Find('controls') <> nil then
  begin
    Need(AConfig.Find('controls').JSONType = jtObject, 'Musical controls must be an object');
    LControls := DecodeStudioMusicalControls(AConfig.Objects['controls']);
    if AConfig.Find('form') <> nil then
    begin
      Need(AConfig.Objects['controls'].Integers['tonic_bias'] = 0,
        'Experimental structure currently requires a neutral chord preference');
      for LIndex := 0 to High(LControls) do
        Need((LControls[LIndex].ActivityBias = 0) and
          (LControls[LIndex].Expression.VelocityPercent = 100) and
          (LControls[LIndex].Expression.GatePercent = 100),
          'Experimental structure currently requires neutral activity and 100% note strength/length');
    end;
  end;
  if AConfig.Find('mode') <> nil then
  begin
    Need(AConfig.Find('mode').JSONType = jtString, 'Accompaniment mode must be text');
    Need((AConfig.Strings['mode'] = 'major') or (AConfig.Strings['mode'] = 'natural_minor'),
      'Choose major or natural minor accompaniment');
  end;
  Number(AConfig, 'tempo_bpm', 40, 240);
  Number(AConfig, 'tonic', 0, 11);
  Number(AConfig, 'cells', 1, LMaximumCells);
  LValue := AConfig.Find('instruments');
  Need((LValue <> nil) and (LValue.JSONType = jtArray) and
    (TJSONArray(LValue).Count = 3), 'Choose three pitched instruments');
  ValidateStudioInstrumentNames(TJSONArray(LValue));
  LValue := AConfig.Find('levels');
  Need((LValue <> nil) and (LValue.JSONType = jtArray) and
    (TJSONArray(LValue).Count = 6), 'Choose six part levels');
  for LIndex := 0 to 5 do
  begin
    Need(TJSONArray(LValue)[LIndex].JSONType = jtNumber, 'Part level must be numeric');
    Need((TJSONArray(LValue)[LIndex].AsFloat = TJSONArray(LValue)[LIndex].AsInt64) and
      (TJSONArray(LValue).Integers[LIndex] >= 0) and
      (TJSONArray(LValue).Integers[LIndex] <= 100), 'Part level must be 0..100');
  end;
end;

function DecodeStudioMusicalControls(const AControls: TJSONObject): TMusicalPartControls;
var
  LParts: TJSONData;
  LPart: TJSONObject;
  LIndex: Integer;
  LField: Integer;
begin
  Result := nil;
  SetLength(Result, 3);
  for LIndex := 0 to 2 do Result[LIndex] := DefaultMusicalPartControl;
  if AControls = nil then Exit;
  Need((AControls.Count = 3) and (AControls.Find('guide') <> nil) and
    (AControls.Find('tonic_bias') <> nil), 'Musical controls need guide, tonic_bias and parts');
  Need(AControls.Find('guide').JSONType = jtBoolean, 'Authored guide choice must be Boolean');
  Number(AControls, 'tonic_bias', -100, 100);
  LParts := AControls.Find('parts');
  Need((LParts <> nil) and (LParts.JSONType = jtArray) and
    (TJSONArray(LParts).Count = 3), 'Musical controls require three pitched parts');
  for LIndex := 0 to 2 do
  begin
    Need(TJSONArray(LParts)[LIndex].JSONType = jtObject, 'Part controls must be an object');
    LPart := TJSONArray(LParts).Objects[LIndex];
    Need(LPart.Count = 5, 'Part controls require pitch bounds, activity, velocity and gate');
    for LField := 0 to LPart.Count - 1 do
      Need(Pos('|' + LPart.Names[LField] + '|',
        '|minimum_pitch|maximum_pitch|activity_bias|velocity_percent|gate_percent|') > 0,
        'Unsupported part control');
    Result[LIndex].MinimumPitch := Number(LPart, 'minimum_pitch', 0, 127);
    Result[LIndex].MaximumPitch := Number(LPart, 'maximum_pitch', 0, 127);
    Result[LIndex].ActivityBias := Number(LPart, 'activity_bias', -100, 100);
    Result[LIndex].Expression.VelocityPercent := Number(LPart, 'velocity_percent', 1, 200);
    Result[LIndex].Expression.GatePercent := Number(LPart, 'gate_percent', 1, 100);
    ValidateMusicalPartControl(Result[LIndex]);
  end;
end;

function CanonicalStudioInstrumentalConfig(const AConfig: TJSONObject): TJSONObject;
var
  LParts: TMusicalPartControls;
  LControls: TJSONObject;
  LRows: TJSONArray;
  LLevels: TJSONArray;
  I: Integer;
begin
  ValidateStudioInstrumentalConfig(AConfig);
  Result := TJSONObject.Create;
  try
    Result.Add('tempo_bpm', AConfig.Integers['tempo_bpm']);
    Result.Add('tonic', AConfig.Integers['tonic']);
    Result.Add('cells', AConfig.Integers['cells']);
    if AConfig.Find('mode') <> nil then Result.Add('mode', AConfig.Strings['mode']);
    if AConfig.Find('form') <> nil then
      Result.Add('form', EncodeStudioForm(DecodeStudioForm(AConfig.Find('form'))));
    Result.Add('instruments', AConfig.Arrays['instruments'].Clone);
    if AConfig.Find('sound_design') <> nil then
    begin
      Result.Add('sound_design', CanonicalStudioSoundDesign(AConfig.Find('sound_design'), StudioInstrumentalRate));
    end;
    if AConfig.Find('multi_graph') <> nil then
      Result.Add('multi_graph', AConfig.Objects['multi_graph'].Clone);
    LLevels := TJSONArray.Create;
    Result.Add('levels', LLevels);
    for I := 0 to 5 do LLevels.Add(AConfig.Arrays['levels'].Integers[I]);
    if AConfig.Find('controls') <> nil then
    begin
      LControls := AConfig.Objects['controls'];
      LParts := DecodeStudioMusicalControls(LControls);
      LRows := TJSONArray.Create;
      Result.Add('controls', TJSONObject.Create(['guide', LControls.Booleans['guide'],
        'tonic_bias', LControls.Integers['tonic_bias'], 'parts', LRows]));
      for I := 0 to High(LParts) do
        LRows.Add(TJSONObject.Create(['minimum_pitch', LParts[I].MinimumPitch,
          'maximum_pitch', LParts[I].MaximumPitch, 'activity_bias', LParts[I].ActivityBias,
          'velocity_percent', LParts[I].Expression.VelocityPercent,
          'gate_percent', LParts[I].Expression.GatePercent]));
    end;
  except
    Result.Free;
    raise;
  end;
end;

end.
