(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.wfc.edit;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson,
  wfc_sequence,
  pythian.progress,
  pythian.music.directions,
  pythian.wfc.graph.inspect;

const
  StudioStyleInspectFormat = 'pythian.studio.style.inspect.v1';
  StudioWfcGraphFormat = 'pythian.studio.wfc.graph.v1';
  StudioWfcEvaluateFormat = 'pythian.studio.wfc.evaluate.v1';

type
  TSkippedRelationshipDirective = record
    LabelText: String;
    Kind: String;
    Strength: String;
    Role: String;
    RelationId: String;
    Reason: String;
  end;
  TSkippedRelationshipDirectives = array of TSkippedRelationshipDirective;

  TResolvedRelationshipSpansReport = record
    SkippedDirectives: TSkippedRelationshipDirectives;
    HardFailures: TWfcHardContradictions;
    MatchedCount: Integer;
    WidenedSeamsCount: Integer;
  end;

{ Read-only deep inspector for a saved Studio style. Decodes the immutable
  .pysg archive to report true DAG ancestry, unique vs duplicate source counts,
  dimensional provenance, blend plan, and parent references. }
function InspectStudioStyle(const ACatalogRoot, AStyleId: String;
  const AProgress: TWorkProgressCallback = nil): TJSONObject;

{ Decodes a TWfcEditScript from a JSON object carrying wfc_script (string)
  and/or wfc_directives (array), resolving optional section ids against ASections. }
function DecodeWfcEditScriptJSON(const AObj: TJSONObject;
  const ASections: TJSONArray; out AScript: TWfcEditScript;
  out AError: String): Boolean;
{ Shared typed translator mapping WFC direction-script relationship directives
  (wdkRelationAnswer / wdkRestBeforeAnswer) into canonical TRelationshipDirectives
  consumed identically by native Pascal, Studio dry-run, worker, and MCP. }
function TranslateScriptToRelationshipDirectives(
  const AScript: TWfcEditScript): TRelationshipDirectives;

{ Strictly resolves wdkRestBeforeAnswer and wdkRelationAnswer directive spans:
  - Always verifies exact PhraseIndex AND exact RelationId (never mutating a
    non-matching relation).
  - Always intersects derived pre-answer rest cells with caller-supplied bars /
    cells / section bounds (even when StartCell >= 0) and handles step 0 cleanly.
  - Records unmatched prefer/mute directives in SkippedDirectives (leaving take
    untouched) and hard-blocks unmatched require/lock directives in HardFailures.
  - When an isolated 1-cell rest_before_answer seam has 0 legal rest tokens in
    the sequence model, widens the co-solved seam strictly inside caller-authorized
    phrase bounds so WFC can reach a legal rest transition. }
function ResolveRelationshipDirectiveSpansChecked(const AResObj: TJSONObject;
  var AScript: TWfcEditScript;
  const AStepsPerBar: Integer; const ATotalCells: Integer;
  const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ACellStates: TWfcCellStateMatrix): TResolvedRelationshipSpansReport;

procedure ResolveRelationshipDirectiveSpans(const AResObj: TJSONObject;
  var AScript: TWfcEditScript);
function EncodeWfcEditScriptJSON(const AScript: TWfcEditScript): TJSONObject;
function EncodeWfcCellInspectionJSON(const AInsp: TWfcCellInspection): TJSONObject;
function EncodeWfcEditEvaluationJSON(const AEval: TWfcEditEvaluation;
  const AScript: TWfcEditScript;
  const AStartFrame, AEndFrame: Int64): TJSONObject;

{ Read-only Studio WFC graph inspector for any completed instrumental job.
  Returns layers/passes, dependencies, composition sections, synchronized role
  lanes, and exact seam-compatible domain_before / domain_after / valid_alternatives
  plus performed notes for the queried (bar/cell, role). }
function InspectStudioWfcGraph(const ACatalogRoot, AJobId: String;
  const ABar: Integer = -1; const ACell: Integer = -1;
  const ARole: String = 'lead'; const APassId: String = ''): TJSONObject;

{ Read-only dry-run evaluator for a WFC direction edit against a completed job.
  Explicitly distinguishes soft_exceptions from hard_contradictions with exact
  conflicting rule labels, origins, and suggested relaxations. }
function EvaluateStudioWfcEdit(const ACatalogRoot, AJobId: String;
  const ARequestObj: TJSONObject): TJSONObject;

{ Evaluates a WFC edit request and builds the canonical instrumental_regenerate
  job payload when valid. When hard_contradictions exist, returns nil and leaves
  AEvalJson populated with the exact conflict report so callers never mutate or
  corrupt the last valid audition. }
function BuildStudioWfcEditJobRequest(const ACatalogRoot, AJobId: String;
  const ARequestObj: TJSONObject; out AEvalJson: TJSONObject): TJSONObject;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  Types,
  wfc_model,
  wfc_sequence_text,
  pythian.audio,
  pythian.chord,
  pythian.music.proposal,
  pythian.music.decisions,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.wfc.layers,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook,
  pythian.wfc.behavior.negotiate,
  pythian.wfc.relationship.bridge,
  pythian.wfc.relationship.trace,
  pythian.wfc.pocket.bridge,
  pythian.wfc.instrumental.policy,
  pythian.wfc.semantic.style,
  pythian.tools.json,
  pythian.tools.studio.jobs,
  pythian.tools.studio.styles,
  pythian.tools.studio.style.json,
  pythian.tools.studio.relationship.trace,
  pythian.tools.studio.decisions;

const
  CMaxInspectCells = 4096;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise EAudio.Create(AMessage);
end;

function InspectStudioStyle(const ACatalogRoot, AStyleId: String;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LRecord, LAncObj: TJSONObject;
  LNodes: TJSONArray;
  LStyle: TSemanticStyle;
  LBytes: TAudioBytes;
  LReport: TSemanticAncestryReport;
  I: Integer;
begin
  LRecord := ReadStudioNamedStyle(ACatalogRoot, AStyleId);
  LStyle := nil;
  Result := nil;
  try
    LBytes := ReadStudioStyleBytes(ACatalogRoot, LRecord.Strings['sha256'], AProgress);
    LStyle := DecodeSemanticStyle(LBytes, nil, nil, AProgress);
    LReport := LStyle.InspectAncestry;

    Result := TJSONObject.Create;
    Result.Add('format', StudioStyleInspectFormat);
    Result.Add('style_id', LRecord.Strings['id']);
    Result.Add('name', LRecord.Find('name').Clone);
    Result.Add('sha256', LRecord.Strings['sha256']);
    Result.Add('bytes', LRecord.Int64s['bytes']);
    Result.Add('sample_rate', LRecord.Integers['sample_rate']);
    Result.Add('tail_frames', LRecord.Int64s['tail_frames']);
    Result.Add('created_at_ms', LRecord.Get('created_at_ms', Int64(0)));
    Result.Add('source_job_id', LRecord.Get('source_job_id', ''));
    Result.Add('has_form', LRecord.Get('has_form', False));
    Result.Add('production_enabled', LRecord.Get('production_enabled', False));
    if (LRecord.Find('kept_relationships') <> nil) and
       (LRecord.Find('kept_relationships').JSONType = jtArray) then
      Result.Add('kept_relationships', LRecord.Arrays['kept_relationships'].Clone);
    if (LRecord.Find('kept_behavior_bundle') <> nil) and
       (LRecord.Find('kept_behavior_bundle').JSONType = jtString) then
      Result.Add('kept_behavior_bundle', LRecord.Strings['kept_behavior_bundle']);
    if (LRecord.Find('settings') <> nil) and (LRecord.Find('settings').JSONType = jtObject) then
    begin
      Result.Add('tempo_bpm', LRecord.Objects['settings'].Get('tempo_bpm', 100));
      if LRecord.Objects['settings'].Find('instruments') <> nil then
        Result.Add('instruments', LRecord.Objects['settings'].Find('instruments').Clone);
    end;

    LAncObj := TJSONObject.Create;
    LAncObj.Add('identity', LReport.Identity);
    LAncObj.Add('depth', LReport.Depth);
    LAncObj.Add('archive_node_count', LReport.ArchiveNodeCount);
    LAncObj.Add('unique_source_count', LReport.UniqueSourceCount);
    LAncObj.Add('duplicate_source_count', LReport.DuplicateSourceCount);
    LAncObj.Add('run_count', LReport.RunCount);
    LAncObj.Add('provider_count', LReport.ProviderCount);
    LAncObj.Add('archive_payload_bytes', LReport.ArchivePayloadBytes);
    LNodes := TJSONArray.Create;
    Result.Add('is_blend_child', (LRecord.Find('blend_plan') <> nil) or
      ((LRecord.Find('parent_styles') is TJSONArray) and (LRecord.Arrays['parent_styles'].Count >= 2)));
    for I := 0 to High(LReport.Nodes) do
    begin
      if (LReport.Nodes[I].Kind >= 2) or (Pos('blend', LowerCase(LReport.Nodes[I].KindName)) > 0) then
        Result.Booleans['is_blend_child'] := True;
      LNodes.Add(TJSONObject.Create([
        'identity', LReport.Nodes[I].Identity,
        'kind', LReport.Nodes[I].Kind,
        'kind_name', LReport.Nodes[I].KindName,
        'parent_left', LReport.Nodes[I].ParentLeft,
        'parent_right', LReport.Nodes[I].ParentRight]));
    end;
    LAncObj.Add('is_blend_child', Result.Booleans['is_blend_child']);
    LAncObj.Add('nodes', LNodes);
    Result.Add('ancestry', LAncObj);

    if (LRecord.Find('parent_styles') <> nil) and (LRecord.Find('parent_styles').JSONType = jtArray) then
      Result.Add('parent_styles', LRecord.Arrays['parent_styles'].Clone)
    else
      Result.Add('parent_styles', TJSONArray.Create);

    if (LRecord.Find('blend_plan') <> nil) and (LRecord.Find('blend_plan').JSONType = jtObject) then
      Result.Add('blend_plan', LRecord.Objects['blend_plan'].Clone);

    if (LRecord.Find('style_blend_analysis') <> nil) and
       (LRecord.Find('style_blend_analysis').JSONType = jtObject) then
      Result.Add('style_blend_analysis', LRecord.Objects['style_blend_analysis'].Clone);

    if (LRecord.Find('source_provenance') <> nil) and
       (LRecord.Find('source_provenance').JSONType = jtObject) then
      Result.Add('source_provenance', LRecord.Objects['source_provenance'].Clone);
  except
    FreeAndNil(Result);
    LStyle.Free;
    LRecord.Free;
    raise;
  end;
  LStyle.Free;
  LRecord.Free;
end;

function ResolveSectionIdsInScript(var AScript: TWfcEditScript;
  const ASections: TJSONArray; out AError: String): Boolean;
var
  I, J, LExactIdx, LRoleIdx, LRoleMatches: Integer;
  LSecId, LRawSecId, LRole, LWant, LMatchIds: String;
  LSecObj: TJSONObject;
  LStartB, LEndB: Integer;
begin
  AError := '';
  Result := True;
  for I := 0 to High(AScript.Directives) do
  begin
    LWant := LowerCase(Trim(AScript.Directives[I].SectionId));
    if LWant = '' then Continue;
    if (AScript.Directives[I].StartCell >= 0) or (AScript.Directives[I].EndCell >= 0) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': cannot combine section_id with cell bounds';
      Exit(False);
    end;
    if (ASections = nil) or (ASections.Count = 0) then
    begin
      AError := 'Section "' + AScript.Directives[I].SectionId + '" cannot be resolved: job has no composition_sections';
      Exit(False);
    end;
    LExactIdx := -1;
    LRoleIdx := -1;
    LRoleMatches := 0;
    LMatchIds := '';
    for J := 0 to ASections.Count - 1 do
    begin
      if ASections[J].JSONType <> jtObject then Continue;
      LSecObj := ASections.Objects[J];
      LRawSecId := Trim(LSecObj.Get('section_id', LSecObj.Get('id', '')));
      LSecId := LowerCase(LRawSecId);
      LRole := LowerCase(Trim(LSecObj.Get('kind', LSecObj.Get('role', LSecObj.Get('section_kind', '')))));
      if LSecId = LWant then
      begin
        LExactIdx := J;
        Break;
      end;
      if (LRole <> '') and (LRole = LWant) then
      begin
        Inc(LRoleMatches);
        LRoleIdx := J;
        if LMatchIds <> '' then LMatchIds := LMatchIds + ', ';
        if LRawSecId <> '' then
          LMatchIds := LMatchIds + LRawSecId
        else
          LMatchIds := LMatchIds + Format('bars %d..%d',
            [LSecObj.Get('start_bar', 0), LSecObj.Get('end_bar', LSecObj.Get('start_bar', 0))]);
      end;
    end;
    if LExactIdx >= 0 then
      LSecObj := ASections.Objects[LExactIdx]
    else if LRoleMatches = 1 then
      LSecObj := ASections.Objects[LRoleIdx]
    else if LRoleMatches > 1 then
    begin
      AError := 'Ambiguous section "' + AScript.Directives[I].SectionId +
        '" matches ' + IntToStr(LRoleMatches) + ' sections (' + LMatchIds +
        '); specify an exact section_id';
      Exit(False);
    end
    else
    begin
      AError := 'Unknown section "' + AScript.Directives[I].SectionId + '"';
      Exit(False);
    end;
    { Preserve the inclusive bar contract directly (never subtract 1 from end_bar).
      Reject contradictory bar bounds alongside section_id while still allowing
      round-trip decoding when already-resolved bar bounds match the section exactly. }
    LStartB := LSecObj.Get('start_bar', 0);
    LEndB := LSecObj.Get('end_bar', LStartB);
    if (LStartB < 0) or (LEndB < LStartB) then
    begin
      AError := 'Section "' + AScript.Directives[I].SectionId + '" has invalid bar range';
      Exit(False);
    end;
    if (AScript.Directives[I].StartBar >= 0) or (AScript.Directives[I].EndBar >= 0) then
    begin
      if (AScript.Directives[I].StartBar <> LStartB) or
         (AScript.Directives[I].EndBar <> LEndB) then
      begin
        AError := Format('Directive %d: conflicting bar range %d..%d and section "%s" (%d..%d)',
          [I + 1, AScript.Directives[I].StartBar, AScript.Directives[I].EndBar,
           AScript.Directives[I].SectionId, LStartB, LEndB]);
        Exit(False);
      end;
    end;
    AScript.Directives[I].StartBar := LStartB;
    AScript.Directives[I].EndBar := LEndB;
  end;
end;

function TryReadOptionalBoundField(const ARow: TJSONObject; const AKey: String;
  const AIndex: Integer; out AHasKey: Boolean; out AVal: Integer;
  out AError: String): Boolean;
var
  LNode: TJSONData;
  LF: Double;
begin
  AHasKey := False;
  AVal := -1;
  AError := '';
  LNode := ARow.Find(AKey);
  if (LNode = nil) or (LNode.JSONType = jtNull) then
    Exit(True);
  AHasKey := True;
  if LNode.JSONType <> jtNumber then
  begin
    AError := Format('Directive %d: %s must be an integer', [AIndex + 1, AKey]);
    Exit(False);
  end;
  LF := LNode.AsFloat;
  if IsNan(LF) or IsInfinite(LF) or (Frac(LF) <> 0) or (LF < -1) or (LF > High(Integer)) then
  begin
    AError := Format('Directive %d: invalid %s value (%g); bounds must be non-negative integers or -1 (unset)',
      [AIndex + 1, AKey, LF]);
    Exit(False);
  end;
  AVal := Trunc(LF);
  Result := True;
end;

function DecodeWfcEditScriptJSON(const AObj: TJSONObject;
  const ASections: TJSONArray; out AScript: TWfcEditScript;
  out AError: String): Boolean;
var
  LScriptStr, LStrVal, LOrigin: String;
  LArr, LTokArr: TJSONArray;
  LRow: TJSONObject;
  LDir: TWfcEditDirective;
  I, J, N: Integer;
  LHasScript, LHasDirectives: Boolean;
  LHasSB, LHasEB, LHasSC, LHasEC: Boolean;
begin
  AScript := Default(TWfcEditScript);
  AScript.Origin := 'operator';
  AError := '';
  Result := False;
  if AObj = nil then
  begin
    AError := 'WFC edit request must be an object';
    Exit(False);
  end;

  LOrigin := Trim(AObj.Get('origin', 'operator'));
  if LOrigin = '' then LOrigin := 'operator';

  LScriptStr := Trim(AObj.Get('wfc_script', ''));
  LHasScript := LScriptStr <> '';
  LHasDirectives := (AObj.Find('wfc_directives') <> nil) and
    (AObj.Find('wfc_directives').JSONType = jtArray) and
    (AObj.Arrays['wfc_directives'].Count > 0);
  if LHasScript and LHasDirectives then
  begin
    AError := 'Supply either wfc_script or wfc_directives, not both (use wfc_script_display for display text)';
    Exit(False);
  end;

  if LHasScript then
  begin
    if not ParseWfcDirectionScript(LScriptStr, AScript, AError) then
      Exit(False);
  end;

  if (AObj.Find('seed') <> nil) and (AObj.Find('seed').JSONType = jtNumber) then
    AScript.Seed := Max(0, AObj.Integers['seed']);
  AScript.Origin := LOrigin;

  if LHasDirectives then
  begin
    LArr := AObj.Arrays['wfc_directives'];
    if LArr.Count > 64 then
    begin
      AError := 'Too many WFC directives (maximum 64)';
      Exit(False);
    end;
    for I := 0 to LArr.Count - 1 do
    begin
      if LArr[I].JSONType <> jtObject then
      begin
        AError := 'Each wfc_directives item must be an object';
        Exit(False);
      end;
      LRow := LArr.Objects[I];
      LDir := DefaultWfcEditDirective;
      if not TryParseWfcConstraintStrength(LRow.Get('strength', 'prefer'), LDir.Strength) then
      begin
        AError := 'Invalid directive strength at index ' + IntToStr(I);
        Exit(False);
      end;
      if not TryParseWfcDirectiveKind(LRow.Get('kind', 'tokens'), LDir.Kind) then
      begin
        AError := 'Invalid directive kind at index ' + IntToStr(I);
        Exit(False);
      end;
      LDir.RoleOrProvider := LowerCase(Trim(LRow.Get('role', LRow.Get('provider', ''))));
      if not IsValidWfcRoleOrProvider(LDir.RoleOrProvider) then
      begin
        AError := 'Invalid directive role/provider "' + LDir.RoleOrProvider + '" at index ' + IntToStr(I);
        Exit(False);
      end;
      if not TryReadOptionalBoundField(LRow, 'start_bar', I, LHasSB, LDir.StartBar, AError) then Exit(False);
      if not TryReadOptionalBoundField(LRow, 'end_bar', I, LHasEB, LDir.EndBar, AError) then Exit(False);
      if LHasSB and (not LHasEB) and (LDir.StartBar >= 0) then
        LDir.EndBar := LDir.StartBar;
      if not TryReadOptionalBoundField(LRow, 'start_cell', I, LHasSC, LDir.StartCell, AError) then Exit(False);
      if not TryReadOptionalBoundField(LRow, 'end_cell', I, LHasEC, LDir.EndCell, AError) then Exit(False);
      if LHasSC and (not LHasEC) and (LDir.StartCell >= 0) then
        LDir.EndCell := LDir.StartCell;
      LDir.SectionId := Trim(LRow.Get('section_id', ''));
      LDir.PhraseIndex := LRow.Get('phrase_index', -1);
      LDir.RelationId := Trim(LRow.Get('relation_id', ''));
      LDir.PreAnswerRestSteps := Max(1, Min(4, LRow.Get('pre_answer_rest_steps', 1)));
      LDir.MinPitch := LRow.Get('min_pitch', -1);
      LDir.MaxPitch := LRow.Get('max_pitch', -1);
      LStrVal := LRow.Get('density', 'any');
      if not TryParseWfcDensityDirective(LStrVal, LDir.Density) then
      begin
        AError := 'Invalid density directive "' + LStrVal + '"';
        Exit(False);
      end;
      LDir.Weight := Max(1, Min(64, LRow.Get('weight', 4)));
      LDir.LabelText := Trim(LRow.Get('label', ''));
      LDir.Origin := Trim(LRow.Get('origin', LOrigin));
      if LDir.Origin = '' then LDir.Origin := LOrigin;
      if (LRow.Find('tokens') <> nil) and (LRow.Find('tokens').JSONType = jtArray) then
      begin
        LTokArr := LRow.Arrays['tokens'];
        SetLength(LDir.Tokens, LTokArr.Count);
        for J := 0 to LTokArr.Count - 1 do
          LDir.Tokens[J] := LTokArr.Strings[J];
      end;
      if LDir.LabelText = '' then
        LDir.LabelText := WfcConstraintStrengthName(LDir.Strength) + '_' +
          LDir.RoleOrProvider + '_' + IntToStr(Length(AScript.Directives) + 1);
      N := Length(AScript.Directives);
      SetLength(AScript.Directives, N + 1);
      AScript.Directives[N] := LDir;
    end;
  end;

  for I := 0 to High(AScript.Directives) do
    if AScript.Directives[I].Origin = '' then
      AScript.Directives[I].Origin := LOrigin;

  if not ResolveSectionIdsInScript(AScript, ASections, AError) then
    Exit(False);
  if Length(AScript.Directives) = 0 then
  begin
    AError := 'Supply at least one WFC directive (via wfc_script or wfc_directives)';
    Exit(False);
  end;
  Result := ValidateWfcEditScript(AScript, AError);
end;

function EncodeWfcEditScriptJSON(const AScript: TWfcEditScript): TJSONObject;
var
  LArr, LToks: TJSONArray;
  LRow: TJSONObject;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('seed', AScript.Seed);
  Result.Add('origin', AScript.Origin);
  { Store parsed wfc_directives as the sole executable representation and keep
    human-readable text strictly in wfc_script_display so decode never doubles rules. }
  Result.Add('wfc_script_display', FormatWfcDirectionScript(AScript));
  LArr := TJSONArray.Create;
  for I := 0 to High(AScript.Directives) do
  begin
    LRow := TJSONObject.Create([
      'strength', WfcConstraintStrengthName(AScript.Directives[I].Strength),
      'kind', WfcDirectiveKindName(AScript.Directives[I].Kind),
      'role', AScript.Directives[I].RoleOrProvider,
      'start_bar', AScript.Directives[I].StartBar,
      'end_bar', AScript.Directives[I].EndBar,
      'start_cell', AScript.Directives[I].StartCell,
      'end_cell', AScript.Directives[I].EndCell,
      'section_id', AScript.Directives[I].SectionId,
      'phrase_index', AScript.Directives[I].PhraseIndex,
      'relation_id', AScript.Directives[I].RelationId,
      'pre_answer_rest_steps', AScript.Directives[I].PreAnswerRestSteps,
      'min_pitch', AScript.Directives[I].MinPitch,
      'max_pitch', AScript.Directives[I].MaxPitch,
      'density', WfcDensityDirectiveName(AScript.Directives[I].Density),
      'weight', AScript.Directives[I].Weight,
      'label', AScript.Directives[I].LabelText,
      'origin', AScript.Directives[I].Origin]);
    LToks := TJSONArray.Create;
    for J := 0 to High(AScript.Directives[I].Tokens) do
      LToks.Add(AScript.Directives[I].Tokens[J]);
    LRow.Add('tokens', LToks);
    LArr.Add(LRow);
  end;
  Result.Add('wfc_directives', LArr);
end;

function EncodeTokenOptionList(const AOpts: TWfcTokenOptions): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AOpts) do
    Result.Add(TJSONObject.Create([
      'token', AOpts[I].Token,
      'human', AOpts[I].HumanLabel,
      'weight', AOpts[I].ObservationWeight,
      'is_chosen', AOpts[I].IsChosen,
      'is_allowed_after', AOpts[I].IsAllowedAfter,
      'preference_multiplier', AOpts[I].PreferenceMultiplier,
      'is_rest', AOpts[I].IsRest]));
end;

function EncodeWfcCellInspectionJSON(const AInsp: TWfcCellInspection): TJSONObject;
var
  LDeps, LAct: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('cell_index', AInsp.CellIndex);
  Result.Add('bar_index', AInsp.BarIndex);
  Result.Add('step_in_bar', AInsp.StepInBar);
  Result.Add('provider_index', AInsp.ProviderIndex);
  Result.Add('provider_key', AInsp.ProviderKey);
  Result.Add('pass_name', AInsp.PassName);
  Result.Add('dimension', AInsp.Dimension);
  Result.Add('origin', AInsp.Origin);
  Result.Add('chosen_token', AInsp.ChosenToken);
  Result.Add('chosen_human', AInsp.ChosenHuman);
  Result.Add('chosen_state_index', AInsp.ChosenStateIndex);
  Result.Add('prev_state_index', AInsp.PrevStateIndex);
  Result.Add('next_state_index', AInsp.NextStateIndex);
  Result.Add('vocabulary_size', AInsp.VocabularySize);
  Result.Add('state_count', AInsp.StateCount);
  Result.Add('domain_source', AInsp.DomainSource);
  Result.Add('has_seam_contradiction', AInsp.HasSeamContradiction);
  LDeps := TJSONArray.Create;
  for I := 0 to High(AInsp.Dependencies) do LDeps.Add(AInsp.Dependencies[I]);
  Result.Add('dependencies', LDeps);
  Result.Add('domain_before_count', Length(AInsp.DomainBefore));
  Result.Add('domain_after_count', Length(AInsp.DomainAfter));
  Result.Add('domain_before', EncodeTokenOptionList(AInsp.DomainBefore));
  Result.Add('domain_after', EncodeTokenOptionList(AInsp.DomainAfter));
  Result.Add('valid_alternatives', EncodeTokenOptionList(AInsp.ValidAlternatives));
  LAct := TJSONArray.Create;
  for I := 0 to High(AInsp.ActiveConstraints) do
    LAct.Add(TJSONObject.Create([
      'label', AInsp.ActiveConstraints[I].RuleLabel,
      'strength', WfcConstraintStrengthName(AInsp.ActiveConstraints[I].Strength),
      'origin', AInsp.ActiveConstraints[I].Origin,
      'summary', AInsp.ActiveConstraints[I].Summary,
      'matched_tokens', AInsp.ActiveConstraints[I].MatchedTokens]));
  Result.Add('active_constraints', LAct);
end;

function EncodeWfcEditEvaluationJSON(const AEval: TWfcEditEvaluation;
  const AScript: TWfcEditScript;
  const AStartFrame, AEndFrame: Int64): TJSONObject;
var
  LSoftArr, LHardArr, LRules, LOrgs, LPrev, LArmed, LProvs, LSpansArr, LSpanParts: TJSONArray;
  LRow: TJSONObject;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', StudioWfcEvaluateFormat);
  Result.Add('valid', AEval.Valid);
  if AEval.ScopeError <> '' then
    Result.Add('scope_error', AEval.ScopeError);
  Result.Add('effective_rule_count', Length(AScript.Directives));
  Result.Add('has_hard_contradiction', AEval.HasHardContradiction);
  Result.Add('has_soft_exceptions', AEval.HasSoftExceptions);
  Result.Add('resolved_script', FormatWfcDirectionScript(AScript));
  Result.Add('origin', AScript.Origin);
  Result.Add('seed', AScript.Seed);
  Result.Add('start_cell', AEval.ResolvedStartCell);
  Result.Add('end_cell', AEval.ResolvedEndCell);
  Result.Add('start_frame', AStartFrame);
  Result.Add('end_frame', AEndFrame);
  Result.Add('edit_harmony', AEval.EditHarmony);
  Result.Add('edit_rhythm', AEval.EditRhythm);

  LArmed := TJSONArray.Create;
  for I := 0 to 5 do LArmed.Add(AEval.ArmedParts[I]);
  Result.Add('armed_parts', LArmed);

  LProvs := TJSONArray.Create;
  for I := 0 to High(AEval.AffectedProviders) do LProvs.Add(AEval.AffectedProviders[I]);
  Result.Add('affected_providers', LProvs);

  LSpansArr := TJSONArray.Create;
  for I := 0 to High(AEval.ResolvedSpans) do
  begin
    LSpanParts := TJSONArray.Create;
    for J := 0 to 5 do
      LSpanParts.Add((AEval.ResolvedSpans[I].PartMask and Byte(1 shl J)) <> 0);
    LRow := TJSONObject.Create([
      'start_cell', AEval.ResolvedSpans[I].StartCell,
      'end_cell', AEval.ResolvedSpans[I].EndCell,
      'edit_harmony', AEval.ResolvedSpans[I].EditHarmony,
      'edit_rhythm', AEval.ResolvedSpans[I].EditRhythm]);
    LRow.Add('armed_parts', LSpanParts);
    LSpansArr.Add(LRow);
  end;
  Result.Add('resolved_spans', LSpansArr);

  LSoftArr := TJSONArray.Create;
  for I := 0 to High(AEval.SoftExceptions) do
    LSoftArr.Add(TJSONObject.Create([
      'cell_index', AEval.SoftExceptions[I].CellIndex,
      'bar_index', AEval.SoftExceptions[I].BarIndex,
      'provider_key', AEval.SoftExceptions[I].ProviderKey,
      'pass_name', AEval.SoftExceptions[I].PassName,
      'rule_label', AEval.SoftExceptions[I].RuleLabel,
      'origin', AEval.SoftExceptions[I].Origin,
      'reason', AEval.SoftExceptions[I].Reason,
      'remaining_alternatives', AEval.SoftExceptions[I].RemainingAlternatives]));
  Result.Add('soft_exceptions', LSoftArr);

  LHardArr := TJSONArray.Create;
  for I := 0 to High(AEval.HardContradictions) do
  begin
    LRules := TJSONArray.Create;
    for J := 0 to High(AEval.HardContradictions[I].ConflictingRules) do
      LRules.Add(AEval.HardContradictions[I].ConflictingRules[J]);
    LOrgs := TJSONArray.Create;
    for J := 0 to High(AEval.HardContradictions[I].ConflictingOrigins) do
      LOrgs.Add(AEval.HardContradictions[I].ConflictingOrigins[J]);
    LRow := TJSONObject.Create([
      'cell_index', AEval.HardContradictions[I].CellIndex,
      'bar_index', AEval.HardContradictions[I].BarIndex,
      'provider_key', AEval.HardContradictions[I].ProviderKey,
      'pass_name', AEval.HardContradictions[I].PassName,
      'domain_before_count', AEval.HardContradictions[I].DomainBeforeCount,
      'reason', AEval.HardContradictions[I].Reason,
      'suggested_relaxation', AEval.HardContradictions[I].SuggestedRelaxation]);
    LRow.Add('conflicting_rules', LRules);
    LRow.Add('conflicting_origins', LOrgs);
    LHardArr.Add(LRow);
  end;
  Result.Add('hard_contradictions', LHardArr);

  LPrev := TJSONArray.Create;
  for I := 0 to High(AEval.PreviewCells) do
    LPrev.Add(EncodeWfcCellInspectionJSON(AEval.PreviewCells[I]));
  Result.Add('preview_cells', LPrev);
end;

type
  TLoadedJobGraph = record
    JobObj: TJSONObject;
    RootJobObj: TJSONObject;
    StreamMetaObj: TJSONObject;
    ResObj: TJSONObject;
    ModelMetaObj: TJSONObject;
    Models: array of TWfcSequenceModel;
    Labels: TLayerNames;
    CellTokens: TWfcCellTokenMatrix;
    CellStates: TWfcCellStateMatrix;
    CellStartFrames: array of Int64;
    CellFrameCounts: array of Int64;
    TotalCells: Integer;
    StepsPerBar: Integer;
    SampleRate: Integer;
    MusicFrames: Int64;
    TempoBpm: Integer;
    HasContext: Boolean;
    IsChordRhythm: Boolean;
    MaterialOrigin: String;
    Policies: TInstrumentalProviderPolicies;
  end;

procedure FreeLoadedJobGraph(var AG: TLoadedJobGraph);
var
  I: Integer;
begin
  for I := 0 to High(AG.Models) do
    FreeAndNil(AG.Models[I]);
  AG.Models := nil;
  FreeAndNil(AG.StreamMetaObj);
  FreeAndNil(AG.RootJobObj);
  FreeAndNil(AG.JobObj);
end;

procedure LoadJobGraphData(const ACatalogRoot, AJobId: String;
  out AG: TLoadedJobGraph; const ALoadPolicies: Boolean);
var
  LDecReceipt, LReqTmp: TJSONObject;
  LStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LModelsArr, LLabelsArr: TJSONArray;
  LCellIdx, I, P, MIdx, LCap: Integer;
  LFramePos: Int64;
  LStyle: TSemanticStyle;
  LDef: TSemanticStyleDefinition;
  LStyleSha, LRootId, LMetaPath: String;
begin
  AG := Default(TLoadedJobGraph);
  AG.JobObj := ReadStudioJob(ACatalogRoot, AJobId);
  try
    Need((AG.JobObj.Get('status', '') = 'completed') and
      (AG.JobObj.Find('results') <> nil) and
      (AG.JobObj.Find('results').JSONType = jtObject),
      'WFC graph inspection requires a completed Studio instrumental job');
    AG.ResObj := AG.JobObj.Objects['results'];
    AG.ModelMetaObj := AG.ResObj;

    if (AG.ModelMetaObj.Find('models') = nil) or (AG.ModelMetaObj.Find('model_labels') = nil) then
    begin
      LMetaPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'instrumental-stream-completed.json';
      if not FileExists(LMetaPath) then
      begin
        LRootId := Trim(AG.ResObj.Get('replay_source_job_id', AG.ResObj.Get('parent_job_id', '')));
        if LRootId = '' then
        begin
          try
            LReqTmp := ReadStudioJobRequest(ACatalogRoot, AJobId);
            try
              LRootId := Trim(LReqTmp.Get('replay_source_job_id', LReqTmp.Get('parent_job_id', '')));
            finally
              LReqTmp.Free;
            end;
          except
            LRootId := '';
          end;
        end;
        if LRootId <> '' then
          LMetaPath := StudioJobDirectory(ACatalogRoot, LRootId) + PathDelim + 'instrumental-stream-completed.json';
      end;

      if FileExists(LMetaPath) then
      begin
        AG.StreamMetaObj := ReadStudioJSON(LMetaPath);
        AG.ModelMetaObj := AG.StreamMetaObj;
      end
      else
      begin
        LRootId := Trim(AG.ResObj.Get('replay_source_job_id', AG.ResObj.Get('parent_job_id', '')));
        Need(LRootId <> '', 'Job has no retained WFC models');
        AG.RootJobObj := ReadStudioJob(ACatalogRoot, LRootId);
        Need((AG.RootJobObj.Find('results') <> nil) and
          (AG.RootJobObj.Find('results').JSONType = jtObject),
          'Parent job has no retained WFC models');
        AG.ModelMetaObj := AG.RootJobObj.Objects['results'];
      end;
    end;

    Need((AG.ModelMetaObj.Find('models') <> nil) and (AG.ModelMetaObj.Find('models').JSONType = jtArray) and
      (AG.ModelMetaObj.Find('model_labels') <> nil) and (AG.ModelMetaObj.Find('model_labels').JSONType = jtArray),
      'Saved job lacks retained WFC models');

    LModelsArr := AG.ModelMetaObj.Arrays['models'];
    LLabelsArr := AG.ModelMetaObj.Arrays['model_labels'];
    Need(LModelsArr.Count = LLabelsArr.Count, 'Retained model count differs from label count');

    SetLength(AG.Models, LModelsArr.Count);
    SetLength(AG.Labels, LModelsArr.Count);
    for I := 0 to LModelsArr.Count - 1 do
    begin
      AG.Labels[I] := LLabelsArr.Strings[I];
      AG.Models[I] := DecodeWfcSequenceText(LModelsArr.Strings[I]);
    end;

    AG.SampleRate := 48000;
    if (AG.ResObj.Find('outputs') <> nil) and (AG.ResObj.Find('outputs').JSONType = jtArray) and
       (AG.ResObj.Arrays['outputs'].Count > 0) and (AG.ResObj.Arrays['outputs'][0].JSONType = jtObject) then
      AG.SampleRate := Max(8000, AG.ResObj.Arrays['outputs'].Objects[0].Get('sample_rate', 48000));

    AG.TempoBpm := 100;
    if (AG.ResObj.Find('settings') <> nil) and (AG.ResObj.Find('settings').JSONType = jtObject) then
      AG.TempoBpm := Max(30, AG.ResObj.Objects['settings'].Get('tempo_bpm', 100));

    AG.StepsPerBar := 8;
    AG.HasContext := AG.ModelMetaObj.Get('context_binding', 'none') <> 'none';
    AG.IsChordRhythm := AG.ModelMetaObj.Get('context_binding', '') = 'chord_rhythm';
    AG.MaterialOrigin := AG.ModelMetaObj.Get('material_origin', 'measured');

    Need((AG.ResObj.Find('decisions') <> nil) and (AG.ResObj.Find('decisions').JSONType = jtObject),
      'Saved job has no retained WFC decision journal');
    LDecReceipt := AG.ResObj.Objects['decisions'];
    AG.MusicFrames := LDecReceipt.Get('music_frames', Int64(0));

    SetLength(AG.CellTokens, Length(AG.Models));
    SetLength(AG.CellStates, Length(AG.Models));
    LCap := Min(CMaxInspectCells, Max(64, Integer(LDecReceipt.Get('cells', Int64(256)))));
    SetLength(AG.CellStartFrames, LCap);
    SetLength(AG.CellFrameCounts, LCap);
    for I := 0 to High(AG.Models) do
    begin
      SetLength(AG.CellTokens[I], LCap);
      SetLength(AG.CellStates[I], LCap);
      for P := 0 to LCap - 1 do AG.CellStates[I][P] := -1;
    end;

    LStream := OpenStudioDecisionJournal(ACatalogRoot, LDecReceipt);
    try
      LReader := TMusicDecisionReader.Create(LStream);
      try
        LCellIdx := 0;
        LFramePos := 0;
        while LReader.TryNext(LChunk) do
        begin
          for I := 0 to High(LChunk.Cells) do
          begin
            if LCellIdx >= CMaxInspectCells then Break;
            if LCellIdx >= LCap then
            begin
              LCap := Min(CMaxInspectCells, LCap * 2);
              SetLength(AG.CellStartFrames, LCap);
              SetLength(AG.CellFrameCounts, LCap);
              for MIdx := 0 to High(AG.Models) do
              begin
                SetLength(AG.CellTokens[MIdx], LCap);
                SetLength(AG.CellStates[MIdx], LCap);
              end;
            end;
            AG.CellStartFrames[LCellIdx] := LFramePos;
            AG.CellFrameCounts[LCellIdx] := LChunk.Cells[I].FrameCount;
            Inc(LFramePos, LChunk.Cells[I].FrameCount);
            for P := 0 to High(LChunk.Providers) do
            begin
              for MIdx := 0 to High(AG.Labels) do
                if LowerCase(CanonicalWfcPolicyProviderKey(String(LChunk.Providers[P].Key))) =
                   LowerCase(CanonicalWfcPolicyProviderKey(AG.Labels[MIdx])) then
                begin
                  if I <= High(LChunk.Providers[P].Tokens) then
                    AG.CellTokens[MIdx][LCellIdx] := UTF8String(String(LChunk.Providers[P].Tokens[I]));
                  if I <= High(LChunk.Providers[P].States) then
                    AG.CellStates[MIdx][LCellIdx] := LChunk.Providers[P].States[I]
                  else
                    AG.CellStates[MIdx][LCellIdx] := -1;
                  Break;
                end;
            end;
            Inc(LCellIdx);
          end;
          if LCellIdx >= CMaxInspectCells then Break;
        end;
        AG.TotalCells := LCellIdx;
        if AG.MusicFrames <= 0 then AG.MusicFrames := LFramePos;
      finally
        LReader.Free;
      end;
    finally
      LStream.Free;
    end;

    SetLength(AG.CellStartFrames, AG.TotalCells);
    SetLength(AG.CellFrameCounts, AG.TotalCells);
    for I := 0 to High(AG.Models) do
    begin
      SetLength(AG.CellTokens[I], AG.TotalCells);
      SetLength(AG.CellStates[I], AG.TotalCells);
    end;

    if ALoadPolicies and
       (AG.ResObj.Find('style_candidate') <> nil) and
       (AG.ResObj.Find('style_candidate').JSONType = jtObject) and
       (AG.ResObj.Objects['style_candidate'].Get('status', '') = 'ready') then
    begin
      LStyleSha := AG.ResObj.Objects['style_candidate'].Get('sha256', '');
      if LStyleSha <> '' then
      begin
        try
          LStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot, LStyleSha));
          try
            LDef := LStyle.CopyDefinition;
            AG.Policies := SemanticStylePolicies(LDef);
          finally
            LStyle.Free;
          end;
        except
          AG.Policies := nil;
        end;
      end;
    end;
  except
    FreeLoadedJobGraph(AG);
    raise;
  end;
end;

function ExtractPerformedNotesInSpan(const ACatalogRoot: String;
  const AResObj: TJSONObject; const AStartFrame, AEndFrame: Int64;
  const ASampleRate: Integer): TJSONArray;
const
  CPartNames: array[0..5] of String = ('bass', 'harmony', 'lead', 'kick', 'snare', 'hat');
var
  LReceipt: TJSONObject;
  LStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  I, P, T: Integer;
  LFramePos, LCellEnd: Int64;
  LNoteArr: TJSONArray;
  LActStr: String;
begin
  Result := TJSONArray.Create;
  if (AResObj.Find('performed_decisions') <> nil) and
     (AResObj.Find('performed_decisions').JSONType = jtObject) then
    LReceipt := AResObj.Objects['performed_decisions']
  else if (AResObj.Find('decisions') <> nil) and
          (AResObj.Find('decisions').JSONType = jtObject) then
    LReceipt := AResObj.Objects['decisions']
  else
    Exit;

  try
    LStream := OpenStudioDecisionJournal(ACatalogRoot, LReceipt);
    try
      LReader := TMusicDecisionReader.Create(LStream);
      try
        LFramePos := 0;
        while LReader.TryNext(LChunk) do
        begin
          for I := 0 to High(LChunk.Cells) do
          begin
            LCellEnd := LFramePos + LChunk.Cells[I].FrameCount;
            if (LCellEnd > AStartFrame) and (LFramePos < AEndFrame) then
            begin
              for P := 0 to Min(5, High(LChunk.Cells[I].Parts)) do
              begin
                if LChunk.Cells[I].Parts[P].Action = caRest then Continue;
                if LChunk.Cells[I].Parts[P].Action = caAttack then LActStr := 'attack'
                else LActStr := 'hold';
                LNoteArr := TJSONArray.Create;
                for T := 0 to High(LChunk.Cells[I].Parts[P].Tones) do
                  LNoteArr.Add(LChunk.Cells[I].Parts[P].Tones[T].Pitch);
                Result.Add(TJSONObject.Create([
                  'part', CPartNames[P],
                  'action', LActStr,
                  'start_frame', LFramePos,
                  'end_frame', LCellEnd,
                  'start_sec', Round((1.0 * LFramePos / Max(1, ASampleRate)) * 1000.0) / 1000.0,
                  'pitches', LNoteArr]));
              end;
            end;
            LFramePos := LCellEnd;
            if LFramePos >= AEndFrame then Exit;
          end;
        end;
      finally
        LReader.Free;
      end;
    finally
      LStream.Free;
    end;
  except
    { Return partial notes cleanly without failing graph inspection }
  end;
end;

function LoadActiveJobWfcDirectives(const ACatalogRoot, AJobId: String;
  const AResObj: TJSONObject; const ASections: TJSONArray): TWfcEditDirectives;
var
  LReqObj, LNoteEditObj, LTrailObj: TJSONObject;
  LScript: TWfcEditScript;
  LErr, LScriptTxt: String;
begin
  Result := nil;
  LReqObj := nil;
  try
    try
      LReqObj := ReadStudioJobRequest(ACatalogRoot, AJobId);
    except
      LReqObj := nil;
    end;
    if (LReqObj <> nil) and (LReqObj.Find('note_edit') <> nil) and
       (LReqObj.Find('note_edit').JSONType = jtObject) then
    begin
      LNoteEditObj := LReqObj.Objects['note_edit'];
      if ((LNoteEditObj.Find('wfc_directives') <> nil) and
          (LNoteEditObj.Find('wfc_directives').JSONType = jtArray) and
          (LNoteEditObj.Arrays['wfc_directives'].Count > 0)) or
         (Trim(LNoteEditObj.Get('wfc_script', '')) <> '') then
      begin
        if DecodeWfcEditScriptJSON(LNoteEditObj, ASections, LScript, LErr) and
           (Length(LScript.Directives) > 0) then
          Exit(LScript.Directives);
      end;
    end;
  finally
    LReqObj.Free;
  end;

  if (AResObj <> nil) and (AResObj.Find('wfc_edit_trail') <> nil) and
     (AResObj.Find('wfc_edit_trail').JSONType = jtObject) then
  begin
    LTrailObj := AResObj.Objects['wfc_edit_trail'];
    LScriptTxt := Trim(LTrailObj.Get('resolved_script', ''));
    if (LScriptTxt <> '') and ParseWfcDirectionScript(LScriptTxt, LScript, LErr) and
       (Length(LScript.Directives) > 0) then
      Exit(LScript.Directives);
  end;
end;

function InspectStudioWfcGraph(const ACatalogRoot, AJobId: String;
  const ABar, ACell: Integer; const ARole: String;
  const APassId: String): TJSONObject;
var
  LG: TLoadedJobGraph;
  LPasses: TWfcGraphPassInfos;
  LPassesArr, LDimsArr, LLanesArr, LBarCellsArr, LDepsArr: TJSONArray;
  LBarStartSecsArr, LBarEndSecsArr, LSectionsArr: TJSONArray;
  LPassObj, LLaneObj, LSelObj, LProdObj, LPhraseObj, LBarObj, LPhrObj, LOptObj: TJSONObject;
  LProdBarsArr, LPhrasesArr, LGrooveOptsArr, LMotifPrevArr, LDomArr, LActArr: TJSONArray;
  LProvs: TIntegerDynArray;
  LSelProv, LSelCell, LSelBar, LTotalBars, LMaxBars, I, J, B, C, LActiveCnt, LChSt, LPrSt, LNxSt: Integer;
  LProdVocab, LProdStates, LPhraseVocab, LPhraseStates, LFirstCellOfBar, LLastCellOfBar: Integer;
  LInsp: TWfcCellInspection;
  LCellStartF, LCellEndF, LBarStartF, LBarEndF, LTick: Int64;
  LOriginKind, LTok, LRepTok, LNormPassId, LSelectedPassId, LChosenTok, LChosenHuman: String;
  LActiveDirs: TWfcEditDirectives;
  LDistinct: TStringList;
  LMatchedScope: Boolean;
  LRelRep: TRelationshipTraceReport;
  LBridgesArr, LContribsArr, LRecBridgesArr, LRecPocketsArr, LIntPocketsArr: TJSONArray;
  LBrObj, LContribObj, LRecBrObj, LRecPocketObj, LIntPocketObj: TJSONObject;
  LCorp: TLearnedProductionCorpus;
  LBkDec: TBassKitPocketDecision;
  LPrevGrooveIdx, LPinGrooveIdx, LRecGrooveIdx, LRecPocketGroove, K: Integer;
  LGlobalBridgeEnabled, LBrEnabled, LBrMuted: Boolean;
  LRecSrc, LPocketStage, LRevisedPass, LRevReason: String;
  LEnt: TRelationshipTraceEntry;
  LCntb: TSupportContribution;
begin
  LoadJobGraphData(ACatalogRoot, AJobId, LG, True);
  Result := nil;
  try
    LTotalBars := Max(1, (LG.TotalCells + LG.StepsPerBar - 1) div LG.StepsPerBar);
    LOriginKind := 'measured';
    if Pos('authored', LowerCase(LG.MaterialOrigin)) > 0 then LOriginKind := 'proposed'
    else if (LG.ResObj.Find('note_edit') <> nil) or (LG.ResObj.Find('wfc_edit_trail') <> nil) then
      LOriginKind := 'operator';

    LPasses := DescribeWfcGraphPasses(LG.Models, LG.Labels, LG.HasContext,
      LG.IsChordRhythm, LOriginKind);

    Result := TJSONObject.Create;
    Result.Add('format', StudioWfcGraphFormat);
    Result.Add('job_id', AJobId);
    Result.Add('tempo_bpm', LG.TempoBpm);
    Result.Add('sample_rate', LG.SampleRate);
    Result.Add('steps_per_bar', LG.StepsPerBar);
    Result.Add('total_cells', LG.TotalCells);
    Result.Add('total_bars', LTotalBars);
    Result.Add('music_frames', LG.MusicFrames);
    Result.Add('context_binding', LG.ModelMetaObj.Get('context_binding', 'none'));
    Result.Add('material_origin', LG.MaterialOrigin);
    Result.Add('origin_kind', LOriginKind);

    LDimsArr := TJSONArray.Create(['form', 'harmony', 'rhythm', 'melody', 'expression', 'sound', 'instruments']);
    Result.Add('dimensions', LDimsArr);

    LProdObj := nil;
    if (LG.ResObj.Find('production_graph') <> nil) and (LG.ResObj.Find('production_graph').JSONType = jtObject) and
       LG.ResObj.Objects['production_graph'].Get('enabled', False) then
      LProdObj := LG.ResObj.Objects['production_graph']
    else if (LG.ModelMetaObj <> nil) and (LG.ModelMetaObj.Find('production_graph') <> nil) and
            (LG.ModelMetaObj.Find('production_graph').JSONType = jtObject) and
            LG.ModelMetaObj.Objects['production_graph'].Get('enabled', False) then
      LProdObj := LG.ModelMetaObj.Objects['production_graph'];

    LPhraseObj := nil;
    if (LG.ResObj.Find('phrase_graph') <> nil) and (LG.ResObj.Find('phrase_graph').JSONType = jtObject) then
      LPhraseObj := LG.ResObj.Objects['phrase_graph']
    else if (LG.ModelMetaObj <> nil) and (LG.ModelMetaObj.Find('phrase_graph') <> nil) and
            (LG.ModelMetaObj.Find('phrase_graph').JSONType = jtObject) then
      LPhraseObj := LG.ModelMetaObj.Objects['phrase_graph'];

    LPassesArr := TJSONArray.Create;
    { Include Layer 2/3 architectural passes with real derived state/vocabulary counts and unique pass_id }
    if LProdObj <> nil then
    begin
      LProdVocab := 0;
      LProdStates := 0;
      if (LProdObj.Find('groove_options') <> nil) and (LProdObj.Find('groove_options').JSONType = jtArray) then
        LProdVocab := LProdObj.Arrays['groove_options'].Count;
      if (LProdObj.Find('bars') <> nil) and (LProdObj.Find('bars').JSONType = jtArray) then
      begin
        LProdBarsArr := LProdObj.Arrays['bars'];
        LProdStates := LProdBarsArr.Count;
        LDistinct := TStringList.Create;
        try
          LDistinct.Sorted := True;
          LDistinct.Duplicates := dupIgnore;
          for I := 0 to LProdBarsArr.Count - 1 do
            if LProdBarsArr[I].JSONType = jtObject then
              LDistinct.Add(LProdBarsArr.Objects[I].Get('arc', '') + '|' +
                LProdBarsArr.Objects[I].Get('texture', '') + '|' +
                LProdBarsArr.Objects[I].Get('groove_pattern', ''));
          if LDistinct.Count > LProdVocab then
            LProdVocab := LDistinct.Count;
        finally
          LDistinct.Free;
        end;
      end;
      LPassesArr.Add(TJSONObject.Create([
        'index', -2, 'layer_level', 2, 'pass_id', 'layer2.production_graph',
        'name', 'Production Macro Arcs & Density',
        'provider_key', 'layer2.production_graph', 'dimension', 'form', 'role', 'form',
        'vocabulary_size', LProdVocab, 'bar_count', LProdStates,
        'state_count', 0, 'state_count_recorded', False,
        'choice_source', 'recorded_collapse', 'domain_source', 'unrecorded',
        'origin', LOriginKind,
        'dependencies', TJSONArray.Create]));
    end;
    if LPhraseObj <> nil then
    begin
      LPhraseVocab := LPhraseObj.Get('mined_motif_count', 0);
      if (LPhraseVocab <= 0) and (LPhraseObj.Find('motifs_preview') <> nil) and
         (LPhraseObj.Find('motifs_preview').JSONType = jtArray) then
        LPhraseVocab := LPhraseObj.Arrays['motifs_preview'].Count;
      if (LPhraseVocab <= 0) and (LPhraseObj.Get('motif_count', 0) > 0) then
        LPhraseVocab := LPhraseObj.Get('motif_count', 0);
      LPhraseStates := LPhraseObj.Get('phrase_count', 0);
      if (LPhraseObj.Find('phrases') <> nil) and (LPhraseObj.Find('phrases').JSONType = jtArray) then
      begin
        LPhrasesArr := LPhraseObj.Arrays['phrases'];
        if LPhraseStates <= 0 then
          LPhraseStates := LPhrasesArr.Count;
        if LPhraseVocab <= 0 then
        begin
          LDistinct := TStringList.Create;
          try
            LDistinct.Sorted := True;
            LDistinct.Duplicates := dupIgnore;
            for I := 0 to LPhrasesArr.Count - 1 do
              if LPhrasesArr[I].JSONType = jtObject then
                LDistinct.Add(LPhrasesArr.Objects[I].Get('role', '') + '|' +
                  IntToStr(LPhrasesArr.Objects[I].Get('motif_slot', -1)));
            LPhraseVocab := LDistinct.Count;
          finally
            LDistinct.Free;
          end;
        end;
      end;
      LPassesArr.Add(TJSONObject.Create([
        'index', -1, 'layer_level', 3, 'pass_id', 'layer3.phrase_graph',
        'name', 'Phrase Motifs & Hook Returns',
        'provider_key', 'layer3.phrase_graph', 'dimension', 'melody', 'role', 'lead',
        'vocabulary_size', LPhraseVocab, 'phrase_count', LPhraseStates,
        'state_count', 0, 'state_count_recorded', False,
        'choice_source', 'recorded_collapse', 'domain_source', 'unrecorded',
        'origin', LOriginKind,
        'dependencies', TJSONArray.Create(['layer2.production_graph'])]));
    end;
    for I := 0 to High(LPasses) do
    begin
      LDepsArr := TJSONArray.Create;
      for J := 0 to High(LPasses[I].Dependencies) do
        LDepsArr.Add(LPasses[I].Dependencies[J]);
      LPassObj := TJSONObject.Create([
        'index', LPasses[I].Index,
        'layer_level', LPasses[I].LayerLevel,
        'pass_id', 'graph1.' + StringReplace(LPasses[I].ProviderKey, ':', '.', [rfReplaceAll]),
        'name', LPasses[I].Name,
        'provider_key', LPasses[I].ProviderKey,
        'dimension', LPasses[I].Dimension,
        'role', LPasses[I].Role,
        'vocabulary_size', LPasses[I].VocabularySize,
        'state_count', LPasses[I].StateCount,
        'state_count_recorded', True,
        'choice_source', 'recorded_collapse',
        'domain_source', 'inferred_neighbor_seam',
        'origin', LPasses[I].Origin]);
      LPassObj.Add('dependencies', LDepsArr);
      LPassesArr.Add(LPassObj);
    end;
    Result.Add('passes', LPassesArr);

    LSectionsArr := nil;
    if (LG.ResObj.Find('composition_sections') <> nil) and
       (LG.ResObj.Find('composition_sections').JSONType = jtArray) then
    begin
      LSectionsArr := LG.ResObj.Arrays['composition_sections'];
      Result.Add('composition_sections', LSectionsArr.Clone);
    end
    else if (LG.ModelMetaObj <> nil) and (LG.ModelMetaObj.Find('composition_sections') <> nil) and
            (LG.ModelMetaObj.Find('composition_sections').JSONType = jtArray) then
    begin
      LSectionsArr := LG.ModelMetaObj.Arrays['composition_sections'];
      Result.Add('composition_sections', LSectionsArr.Clone);
    end
    else
      Result.Add('composition_sections', TJSONArray.Create);

    { Emit exact tempo-varying bar start/end times in seconds for playhead sync }
    LMaxBars := Min(128, LTotalBars);
    LBarStartSecsArr := TJSONArray.Create;
    LBarEndSecsArr := TJSONArray.Create;
    for B := 0 to LMaxBars - 1 do
    begin
      LFirstCellOfBar := B * LG.StepsPerBar;
      LLastCellOfBar := Min(LG.TotalCells - 1, LFirstCellOfBar + LG.StepsPerBar - 1);
      if (LG.TotalCells > 0) and (LFirstCellOfBar < LG.TotalCells) then
      begin
        LBarStartF := LG.CellStartFrames[LFirstCellOfBar];
        LBarEndF := LG.CellStartFrames[LLastCellOfBar] + LG.CellFrameCounts[LLastCellOfBar];
      end
      else
      begin
        LBarStartF := 0;
        LBarEndF := 0;
      end;
      LBarStartSecsArr.Add(Round((1.0 * LBarStartF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
      LBarEndSecsArr.Add(Round((1.0 * LBarEndF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
    end;
    Result.Add('bar_start_secs', LBarStartSecsArr);
    Result.Add('bar_end_secs', LBarEndSecsArr);

    { Build synchronized bar-level lanes across every Graph 1 pass (bounded to 128 bars) }
    LLanesArr := TJSONArray.Create;
    for I := 0 to High(LPasses) do
    begin
      LBarCellsArr := TJSONArray.Create;
      for B := 0 to LMaxBars - 1 do
      begin
        LActiveCnt := 0;
        LRepTok := '';
        for J := 0 to LG.StepsPerBar - 1 do
        begin
          C := B * LG.StepsPerBar + J;
          if C >= LG.TotalCells then Break;
          LTok := String(LG.CellTokens[I][C]);
          if not IsWfcTokenRest(LPasses[I].ProviderKey, LTok) then
          begin
            Inc(LActiveCnt);
            if LRepTok = '' then LRepTok := HumanizeWfcProviderToken(LPasses[I].ProviderKey, LTok);
          end;
        end;
        if LRepTok = '' then LRepTok := 'Rest';
        LBarCellsArr.Add(TJSONObject.Create([
          'bar', B,
          'first_cell', B * LG.StepsPerBar,
          'active_steps', LActiveCnt,
          'summary', LRepTok]));
      end;
      LLaneObj := TJSONObject.Create([
        'provider_index', LPasses[I].Index,
        'pass_id', 'graph1.' + StringReplace(LPasses[I].ProviderKey, ':', '.', [rfReplaceAll]),
        'provider_key', LPasses[I].ProviderKey,
        'pass_name', LPasses[I].Name,
        'role', LPasses[I].Role,
        'dimension', LPasses[I].Dimension,
        'vocabulary_size', LPasses[I].VocabularySize,
        'origin', LPasses[I].Origin]);
      LLaneObj.Add('bars', LBarCellsArr);
      LLanesArr.Add(LLaneObj);
    end;
    Result.Add('lanes', LLanesArr);

    { Load actual active edit directives for this job instead of passing nil }
    LActiveDirs := LoadActiveJobWfcDirectives(ACatalogRoot, AJobId, LG.ResObj, LSectionsArr);

    if ACell >= 0 then LSelCell := Max(0, Min(LG.TotalCells - 1, ACell))
    else if ABar >= 0 then LSelCell := Max(0, Min(LG.TotalCells - 1, ABar * LG.StepsPerBar))
    else LSelCell := 0;
    LSelBar := Max(0, LSelCell div Max(1, LG.StepsPerBar));

    LNormPassId := StringReplace(LowerCase(Trim(APassId)), ':', '.', [rfReplaceAll]);
    LSelectedPassId := '';

    if (LNormPassId = 'layer2.production_graph') and (LProdObj <> nil) and (LG.TotalCells > 0) then
    begin
      LSelectedPassId := 'layer2.production_graph';
      LBarObj := nil;
      if (LProdObj.Find('bars') <> nil) and (LProdObj.Find('bars').JSONType = jtArray) then
      begin
        LProdBarsArr := LProdObj.Arrays['bars'];
        for I := 0 to LProdBarsArr.Count - 1 do
          if (LProdBarsArr[I].JSONType = jtObject) and (LProdBarsArr.Objects[I].Get('bar', -1) = LSelBar) then
          begin
            LBarObj := LProdBarsArr.Objects[I];
            Break;
          end;
      end;
      LSelObj := TJSONObject.Create;
      LSelObj.Add('pass_id', LSelectedPassId);
      LSelObj.Add('cell_index', LSelCell);
      LSelObj.Add('bar_index', LSelBar);
      LSelObj.Add('step_in_bar', LSelCell mod Max(1, LG.StepsPerBar));
      LSelObj.Add('provider_index', -2);
      LSelObj.Add('provider_key', 'layer2.production_graph');
      LSelObj.Add('pass_name', 'Production Macro Arcs & Density');
      LSelObj.Add('dimension', 'form');
      LSelObj.Add('origin', LOriginKind);
      if LBarObj <> nil then
      begin
        LChosenTok := LBarObj.Get('groove_pattern', LBarObj.Get('arc', ''));
        LChosenHuman := Format('%s · %s · %s (%d BPM, dyn %d%%, drums %d%%)',
          [LBarObj.Get('section', 'section'), LBarObj.Get('arc', 'arc'),
           LBarObj.Get('groove_pattern', 'auto'), LBarObj.Get('bar_bpm', LG.TempoBpm),
           LBarObj.Get('dyn_pct', 100), LBarObj.Get('drum_pct', 100)]);
        LSelObj.Add('chosen_token', LChosenTok);
        LSelObj.Add('chosen_human', LChosenHuman);
        LSelObj.Add('choice_source', 'recorded_collapse');
        LSelObj.Add('domain_source', 'unrecorded');
        LSelObj.Add('has_seam_contradiction', LBarObj.Get('voicing_pin_conflict', False));
      end
      else
      begin
        LChosenTok := '';
        LSelObj.Add('chosen_token', '');
        LSelObj.Add('chosen_human', 'Unavailable');
        LSelObj.Add('choice_source', 'unavailable');
        LSelObj.Add('domain_source', 'unavailable');
        LSelObj.Add('has_seam_contradiction', False);
      end;
      LSelObj.Add('chosen_state_index', LSelBar);
      LSelObj.Add('prev_state_index', Max(-1, LSelBar - 1));
      if LSelBar + 1 < LTotalBars then LSelObj.Add('next_state_index', LSelBar + 1)
      else LSelObj.Add('next_state_index', -1);
      LDomArr := TJSONArray.Create;
      if (LProdObj.Find('groove_options') <> nil) and (LProdObj.Find('groove_options').JSONType = jtArray) then
      begin
        LGrooveOptsArr := LProdObj.Arrays['groove_options'];
        for I := 0 to LGrooveOptsArr.Count - 1 do
        begin
          LOptObj := TJSONObject.Create([
            'token', LGrooveOptsArr.Strings[I],
            'human', LGrooveOptsArr.Strings[I],
            'is_chosen', LGrooveOptsArr.Strings[I] = LChosenTok,
            'origin', 'style_catalog_preview']);
          LDomArr.Add(LOptObj);
        end;
      end;
      LSelObj.Add('vocabulary_size', LDomArr.Count);
      LSelObj.Add('catalog_size', LDomArr.Count);
      LSelObj.Add('catalog_preview', LDomArr);
      LSelObj.Add('bar_count', LTotalBars);
      LSelObj.Add('state_count', 0);
      LSelObj.Add('state_count_recorded', False);
      LSelObj.Add('dependencies', TJSONArray.Create);
      LSelObj.Add('domain_before_count', 0);
      LSelObj.Add('domain_after_count', 0);
      LSelObj.Add('domain_before', TJSONArray.Create);
      LSelObj.Add('domain_after', TJSONArray.Create);
      LSelObj.Add('valid_alternatives', TJSONArray.Create);
      LActArr := TJSONArray.Create;
      if (LBarObj <> nil) and LBarObj.Get('voicing_pin_conflict', False) then
        LActArr.Add(TJSONObject.Create([
          'label', 'voicing_pin_conflict',
          'strength', 'soft',
          'origin', LOriginKind,
          'summary', 'Replaced voicing: ' + LBarObj.Get('replaced_voicing', ''),
          'matched_tokens', 1]));
      for I := 0 to High(LActiveDirs) do
        if (LActiveDirs[I].Kind in [wdkArcPin, wdkCadencePin]) or
           (LowerCase(Trim(LActiveDirs[I].RoleOrProvider)) = 'form') then
          LActArr.Add(TJSONObject.Create([
            'label', LActiveDirs[I].LabelText,
            'strength', WfcConstraintStrengthName(LActiveDirs[I].Strength),
            'origin', LActiveDirs[I].Origin,
            'summary', Format('%s %s', [WfcConstraintStrengthName(LActiveDirs[I].Strength), LActiveDirs[I].RoleOrProvider]),
            'matched_tokens', 1]));
      LSelObj.Add('active_constraints', LActArr);
      LFirstCellOfBar := LSelBar * LG.StepsPerBar;
      LLastCellOfBar := Min(LG.TotalCells - 1, LFirstCellOfBar + LG.StepsPerBar - 1);
      LCellStartF := LG.CellStartFrames[Min(LG.TotalCells - 1, LFirstCellOfBar)];
      LCellEndF := LG.CellStartFrames[LLastCellOfBar] + LG.CellFrameCounts[LLastCellOfBar];
      LSelObj.Add('cell_start_frame', LCellStartF);
      LSelObj.Add('cell_end_frame', LCellEndF);
      LSelObj.Add('cell_start_sec', Round((1.0 * LCellStartF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
      LSelObj.Add('cell_end_sec', Round((1.0 * LCellEndF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
      LSelObj.Add('performed_notes', ExtractPerformedNotesInSpan(
        ACatalogRoot, LG.ResObj, LCellStartF, LCellEndF, LG.SampleRate));
      Result.Add('selected_cell', LSelObj);
    end
    else if (LNormPassId = 'layer3.phrase_graph') and (LPhraseObj <> nil) and (LG.TotalCells > 0) then
    begin
      LSelectedPassId := 'layer3.phrase_graph';
      LPhrObj := nil;
      if (LPhraseObj.Find('phrases') <> nil) and (LPhraseObj.Find('phrases').JSONType = jtArray) then
      begin
        LPhrasesArr := LPhraseObj.Arrays['phrases'];
        for I := 0 to LPhrasesArr.Count - 1 do
          if (LPhrasesArr[I].JSONType = jtObject) and
             (LSelBar >= LPhrasesArr.Objects[I].Get('start_bar', 0)) and
             (LSelBar <= LPhrasesArr.Objects[I].Get('end_bar', -1)) then
          begin
            LPhrObj := LPhrasesArr.Objects[I];
            Break;
          end;
      end;
      LSelObj := TJSONObject.Create;
      LSelObj.Add('pass_id', LSelectedPassId);
      LSelObj.Add('cell_index', LSelCell);
      LSelObj.Add('bar_index', LSelBar);
      LSelObj.Add('step_in_bar', LSelCell mod Max(1, LG.StepsPerBar));
      LSelObj.Add('provider_index', -1);
      LSelObj.Add('provider_key', 'layer3.phrase_graph');
      LSelObj.Add('pass_name', 'Phrase Motifs & Hook Returns');
      LSelObj.Add('dimension', 'melody');
      LSelObj.Add('origin', LOriginKind);
      if LPhrObj <> nil then
      begin
        LChosenTok := Format('%s:motif_%d', [LPhrObj.Get('role', 'phrase'), LPhrObj.Get('motif_slot', -1)]);
        LChosenHuman := Format('%s · motif #%d · %s (bars %d–%d)',
          [LPhrObj.Get('role', 'phrase'), LPhrObj.Get('motif_slot', -1),
           LPhrObj.Get('density', 'balanced'),
           LPhrObj.Get('start_bar', LSelBar) + 1, LPhrObj.Get('end_bar', LSelBar) + 1]);
        LSelObj.Add('chosen_token', LChosenTok);
        LSelObj.Add('chosen_human', LChosenHuman);
        LSelObj.Add('chosen_state_index', LPhrObj.Get('phrase', 0));
        LSelObj.Add('choice_source', 'recorded_collapse');
        LSelObj.Add('domain_source', 'unrecorded');
        LSelObj.Add('has_seam_contradiction', False);
      end
      else
      begin
        LChosenTok := '';
        LSelObj.Add('chosen_token', '');
        LSelObj.Add('chosen_human', 'Unavailable');
        LSelObj.Add('chosen_state_index', -1);
        LSelObj.Add('choice_source', 'unavailable');
        LSelObj.Add('domain_source', 'unavailable');
        LSelObj.Add('has_seam_contradiction', False);
      end;
      LSelObj.Add('prev_state_index', -1);
      LSelObj.Add('next_state_index', -1);
      LDomArr := TJSONArray.Create;
      if (LPhraseObj.Find('motifs_preview') <> nil) and (LPhraseObj.Find('motifs_preview').JSONType = jtArray) then
      begin
        LMotifPrevArr := LPhraseObj.Arrays['motifs_preview'];
        for I := 0 to LMotifPrevArr.Count - 1 do
        begin
          LOptObj := TJSONObject.Create([
            'token', 'motif_' + IntToStr(I),
            'human', 'Motif #' + IntToStr(I),
            'is_chosen', (LPhrObj <> nil) and (LPhrObj.Get('motif_slot', -1) = I),
            'origin', 'style_catalog_preview']);
          LDomArr.Add(LOptObj);
        end;
      end;
      LSelObj.Add('vocabulary_size', LDomArr.Count);
      LSelObj.Add('catalog_size', LDomArr.Count);
      LSelObj.Add('catalog_preview', LDomArr);
      LSelObj.Add('phrase_count', LPhraseObj.Get('phrase_count', 0));
      LSelObj.Add('state_count', 0);
      LSelObj.Add('state_count_recorded', False);
      LSelObj.Add('dependencies', TJSONArray.Create(['layer2.production_graph']));
      LSelObj.Add('domain_before_count', 0);
      LSelObj.Add('domain_after_count', 0);
      LSelObj.Add('domain_before', TJSONArray.Create);
      LSelObj.Add('domain_after', TJSONArray.Create);
      LSelObj.Add('valid_alternatives', TJSONArray.Create);
      LActArr := TJSONArray.Create;
      if (LPhrObj <> nil) and (LPhrObj.Get('return_pinned', False) or LPhrObj.Get('return_suggested', False)) then
        LActArr.Add(TJSONObject.Create([
          'label', 'hook_return',
          'strength', IfThen(LPhrObj.Get('return_pinned', False), 'require', 'prefer'),
          'origin', IfThen(LPhrObj.Get('return_pinned', False), 'requested', 'automatic'),
          'summary', Format('Hook return (weight %.2f)', [LPhrObj.Get('return_weight', 0.0)]),
          'matched_tokens', 1]));
      LSelObj.Add('active_constraints', LActArr);
      LFirstCellOfBar := LSelBar * LG.StepsPerBar;
      LLastCellOfBar := Min(LG.TotalCells - 1, LFirstCellOfBar + LG.StepsPerBar - 1);
      LCellStartF := LG.CellStartFrames[Min(LG.TotalCells - 1, LFirstCellOfBar)];
      LCellEndF := LG.CellStartFrames[LLastCellOfBar] + LG.CellFrameCounts[LLastCellOfBar];
      LSelObj.Add('cell_start_frame', LCellStartF);
      LSelObj.Add('cell_end_frame', LCellEndF);
      LSelObj.Add('cell_start_sec', Round((1.0 * LCellStartF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
      LSelObj.Add('cell_end_sec', Round((1.0 * LCellEndF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
      LSelObj.Add('performed_notes', ExtractPerformedNotesInSpan(
        ACatalogRoot, LG.ResObj, LCellStartF, LCellEndF, LG.SampleRate));
      Result.Add('selected_cell', LSelObj);
    end
    else
    begin
      { Resolve selected Graph 1 provider by unique pass_id first, then fallback to ARole }
      LSelProv := -1;
      if LNormPassId <> '' then
      begin
        for I := 0 to High(LPasses) do
          if (LowerCase('graph1.' + StringReplace(LPasses[I].ProviderKey, ':', '.', [rfReplaceAll])) = LNormPassId) or
             (LowerCase(StringReplace(LPasses[I].ProviderKey, ':', '.', [rfReplaceAll])) = LNormPassId) then
          begin
            LSelProv := I;
            Break;
          end;
      end;
      if LSelProv < 0 then
      begin
        LProvs := ResolveWfcProviderIndices(ARole, LG.Labels);
        if Length(LProvs) > 0 then LSelProv := LProvs[0]
        else if Length(LG.Models) > 4 then LSelProv := 4
        else LSelProv := 0;
      end;

      if (LG.TotalCells > 0) and (LSelProv >= 0) and (LSelProv <= High(LG.Models)) then
      begin
        LSelectedPassId := 'graph1.' + StringReplace(LPasses[LSelProv].ProviderKey, ':', '.', [rfReplaceAll]);
        LChSt := LG.CellStates[LSelProv][LSelCell];
        if LSelCell > 0 then LPrSt := LG.CellStates[LSelProv][LSelCell - 1] else LPrSt := -1;
        if LSelCell + 1 < LG.TotalCells then LNxSt := LG.CellStates[LSelProv][LSelCell + 1] else LNxSt := -1;
        LInsp := InspectWfcGraphCell(LG.Models[LSelProv], LSelProv,
          LPasses[LSelProv].ProviderKey, LPasses[LSelProv].Name,
          LPasses[LSelProv].Dimension, LPasses[LSelProv].Origin,
          LPasses[LSelProv].Dependencies,
          LSelCell, LG.StepsPerBar, LG.TotalCells,
          String(LG.CellTokens[LSelProv][LSelCell]), LChSt, LPrSt, LNxSt, LActiveDirs);
        LSelObj := EncodeWfcCellInspectionJSON(LInsp);
        LSelObj.Add('pass_id', LSelectedPassId);
        if LInsp.ChosenToken <> '' then LSelObj.Add('choice_source', 'recorded_collapse')
        else LSelObj.Add('choice_source', 'unavailable');
        LSelObj.Add('state_count_recorded', True);
        { Also expose active inherited style policies covering this provider/cell }
        LActArr := LSelObj.Arrays['active_constraints'];
        for I := 0 to High(LG.Policies) do
        begin
          if LowerCase(CanonicalWfcPolicyProviderKey(LG.Policies[I].Key)) <>
             LowerCase(CanonicalWfcPolicyProviderKey(LPasses[LSelProv].ProviderKey)) then
            Continue;
          for J := 0 to High(LG.Policies[I].Scopes) do
          begin
            LMatchedScope := False;
            if LG.Policies[I].Scopes[J].StepTicks > 0 then
            begin
              LTick := Int64(LSelCell) * LG.Policies[I].Scopes[J].StepTicks;
              LMatchedScope := (LTick >= LG.Policies[I].Scopes[J].StartTick) and
                ((LG.Policies[I].Scopes[J].EndTick <= LG.Policies[I].Scopes[J].StartTick) or
                 (LTick < LG.Policies[I].Scopes[J].EndTick));
            end;
            if LMatchedScope and LG.Policies[I].Scopes[J].HasDomain then
              LActArr.Add(TJSONObject.Create([
                'label', 'inherited_policy_scope',
                'strength', 'lock',
                'origin', IfThen(LG.Policies[I].Scopes[J].Origin <> '', LG.Policies[I].Scopes[J].Origin, 'inherited_style'),
                'summary', Format('Inherited style lock (%d allowed tokens)', [Length(LG.Policies[I].Scopes[J].AllowedTokens)]),
                'matched_tokens', Length(LG.Policies[I].Scopes[J].AllowedTokens)]));
          end;
        end;
        LCellStartF := LG.CellStartFrames[LSelCell];
        LCellEndF := LCellStartF + LG.CellFrameCounts[LSelCell];
        LSelObj.Add('cell_start_frame', LCellStartF);
        LSelObj.Add('cell_end_frame', LCellEndF);
        LSelObj.Add('cell_start_sec', Round((1.0 * LCellStartF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
        LSelObj.Add('cell_end_sec', Round((1.0 * LCellEndF / Max(1, LG.SampleRate)) * 1000.0) / 1000.0);
        LSelObj.Add('performed_notes', ExtractPerformedNotesInSpan(
          ACatalogRoot, LG.ResObj, LCellStartF, LCellEndF, LG.SampleRate));
        Result.Add('selected_cell', LSelObj);
      end;
    end;
    Result.Add('selected_pass_id', LSelectedPassId);

    if (LG.ResObj.Find('wfc_edit_trail') <> nil) and (LG.ResObj.Find('wfc_edit_trail').JSONType = jtObject) then
      Result.Add('wfc_edit_trail', LG.ResObj.Objects['wfc_edit_trail'].Clone);

    { Stage R3.3 / Fifth-Review Finding 5: Attach canonical read-only musical
      relationships & visible Graph-Bridges shared identically by Studio UI and
      MCP studio_wfc_graph_inspect. Prefer generation-time recorded_bridges when
      present; otherwise label provenance honestly. }
    LRelRep := TraceStudioJobRelationships(ACatalogRoot, AJobId, -1);
    Result.Add('relationships', EncodeRelationshipTraceReportJSON(LRelRep));

    LGlobalBridgeEnabled := True;
    if (LG.ResObj.Find('relationship_bridge_enabled') <> nil) and
       (LG.ResObj.Find('relationship_bridge_enabled').JSONType = jtBoolean) then
      LGlobalBridgeEnabled := LG.ResObj.Booleans['relationship_bridge_enabled']
    else if (LG.ModelMetaObj <> nil) and
            (LG.ModelMetaObj.Find('relationship_bridge_enabled') <> nil) and
            (LG.ModelMetaObj.Find('relationship_bridge_enabled').JSONType = jtBoolean) then
      LGlobalBridgeEnabled := LG.ModelMetaObj.Booleans['relationship_bridge_enabled']
    else if (LG.ResObj.Find('settings') <> nil) and (LG.ResObj.Find('settings').JSONType = jtObject) and
            (LG.ResObj.Objects['settings'].Find('directions') <> nil) and
            (LG.ResObj.Objects['settings'].Find('directions').JSONType = jtObject) and
            LG.ResObj.Objects['settings'].Objects['directions'].Get('disable_relationship_bridge', False) then
      LGlobalBridgeEnabled := False;
    Result.Add('relationship_bridge_enabled', LGlobalBridgeEnabled);

    LRecBridgesArr := nil;
    if (LG.ResObj.Find('recorded_bridges') <> nil) and
       (LG.ResObj.Find('recorded_bridges').JSONType = jtArray) then
      LRecBridgesArr := LG.ResObj.Arrays['recorded_bridges']
    else if (LG.ModelMetaObj <> nil) and
            (LG.ModelMetaObj.Find('recorded_bridges') <> nil) and
            (LG.ModelMetaObj.Find('recorded_bridges').JSONType = jtArray) then
      LRecBridgesArr := LG.ModelMetaObj.Arrays['recorded_bridges'];

    LBridgesArr := TJSONArray.Create;
    for I := 0 to High(LRelRep.Entries) do
    begin
      LEnt := LRelRep.Entries[I];
      LRecBrObj := nil;
      if LRecBridgesArr <> nil then
      begin
        for K := 0 to LRecBridgesArr.Count - 1 do
          if (LRecBridgesArr[K].JSONType = jtObject) and
             (LRecBridgesArr.Objects[K].Get('phrase_index', -1) = LEnt.Occurrence.PhraseIndex) then
          begin
            if (LRecBridgesArr.Objects[K].Get('relation_id', '') = LEnt.SourceRef.RelationId) or
               (LRecBrObj = nil) then
              LRecBrObj := LRecBridgesArr.Objects[K];
          end;
      end;

      if LRecBrObj <> nil then
      begin
        LRecSrc := LRecBrObj.Get('record_source', 'recorded_runtime');
        LBrMuted := LRecBrObj.Get('bridge_muted', False);
        LBrEnabled := LGlobalBridgeEnabled and LRecBrObj.Get('enabled', True) and (not LBrMuted);
      end
      else
      begin
        LRecSrc := 'reconstructed_from_saved_plan';
        LBrMuted := False;
        LBrEnabled := LGlobalBridgeEnabled;
      end;

      LBrObj := TJSONObject.Create;
      LBrObj.Add('bridge_id', Format('br_reply_p%d_b%d', [LEnt.Occurrence.PhraseIndex, LEnt.Occurrence.EndBar]));
      LBrObj.Add('kind', 'call_answer');
      { 1-based bar display in UI label while preserving 0-based start_bar/end_bar/phrase_index for scripts }
      LBrObj.Add('label', Format('Phrase %d Call->Answer <-> Bar %d Arc',
        [LEnt.Occurrence.PhraseIndex + 1, LEnt.Occurrence.EndBar + 1]));
      LBrObj.Add('from_graph', 'phrase');
      LBrObj.Add('from_port', 'return_window');
      LBrObj.Add('from_role', 'lead');
      LBrObj.Add('to_graph', 'arrangement');
      LBrObj.Add('to_port', 'arc_options');
      LBrObj.Add('to_role', 'arrangement');
      LBrObj.Add('phrase_index', LEnt.Occurrence.PhraseIndex);
      LBrObj.Add('start_bar', LEnt.Occurrence.StartBar);
      LBrObj.Add('end_bar', LEnt.Occurrence.EndBar);
      LBrObj.Add('relation_id', LEnt.SourceRef.RelationId);
      LBrObj.Add('origin', RelationshipOriginName(LEnt.SourceRef.Origin));
      LBrObj.Add('outcome', RelationshipOutcomeName(LEnt.Outcome));
      LBrObj.Add('record_source', LRecSrc);
      LBrObj.Add('enabled', LBrEnabled);
      LBrObj.Add('bridge_muted', LBrMuted);
      if LRecBrObj <> nil then
      begin
        LBrObj.Add('reply_intent', LRecBrObj.Get('reply_intent', 'auto'));
        LBrObj.Add('chosen_arc', LRecBrObj.Get('chosen_arc', ''));
        LBrObj.Add('required_by_operator', LRecBrObj.Get('required_by_operator', False));
        LBrObj.Add('yielded_to_pin', LRecBrObj.Get('yielded_to_pin', False));
        LBrObj.Add('opened_answer_bar', LRecBrObj.Get('opened_answer_bar', False));
        LBrObj.Add('opened_call_bar', LRecBrObj.Get('opened_call_bar', False));
        LBrObj.Add('donor_example_index', LRecBrObj.Get('donor_example_index', LEnt.SourceRef.ExampleIndex));
        if (LRecBrObj.Find('available_donor_ids') <> nil) and
           (LRecBrObj.Find('available_donor_ids').JSONType = jtArray) then
          LBrObj.Add('available_donor_ids', LRecBrObj.Arrays['available_donor_ids'].Clone);
      end;
      LBrObj.Add('link_offered', LEnt.LinkOffered);
      LBrObj.Add('link_chosen', LEnt.LinkChosen);
      LBrObj.Add('similarity_1000', LEnt.SourceRef.Link.Similarity1000);
      LBrObj.Add('call_step', LEnt.SourceRef.Link.First);
      LBrObj.Add('answer_step', LEnt.SourceRef.Link.Second);
      LBrObj.Add('span_steps', LEnt.SourceRef.Link.Span);
      LBrObj.Add('call_start_sec', Round(LEnt.CallAuditionStartSec * 1000.0) / 1000.0);
      LBrObj.Add('call_end_sec', Round(LEnt.CallAuditionEndSec * 1000.0) / 1000.0);
      LBrObj.Add('answer_start_sec', Round(LEnt.AnswerAuditionStartSec * 1000.0) / 1000.0);
      LBrObj.Add('answer_end_sec', Round(LEnt.AnswerAuditionEndSec * 1000.0) / 1000.0);
      LBrObj.Add('source_span', Format('%s [%d..%d) @%dHz',
        [Copy(LEnt.SourceRef.SourceId, 1, 12), LEnt.SourceRef.FirstFrame,
         LEnt.SourceRef.EndFrame, LEnt.SourceRef.SampleRate]));
      LBrObj.Add('earlier_decision', LEnt.EarlierDecisionThatCouldChange);
      LBrObj.Add('second_tail_varied', LEnt.SecondTailVaried);
      LBrObj.Add('second_tail_kind', LEnt.SecondTailKind);
      LBrObj.Add('second_tail_pitch_delta', LEnt.SecondTailPitchDelta);
      LBrObj.Add('kit_velocity_pct', LEnt.KitVelocityPct);
      if (LRecBrObj <> nil) and (LRecBrObj.Find('contributions') <> nil) and
         (LRecBrObj.Find('contributions').JSONType = jtArray) and
         (LRecBrObj.Arrays['contributions'].Count > 0) then
        LBrObj.Add('contributions', LRecBrObj.Arrays['contributions'].Clone)
      else
      begin
        LContribsArr := TJSONArray.Create;
        if LEnt.SourceRef.Link.Similarity1000 > 0 then
        begin
          LContribObj := TJSONObject.Create;
          LContribObj.Add('behavior_id', Format('measured_reply_p%d', [LEnt.Occurrence.PhraseIndex]));
          LContribObj.Add('evidence_id', LEnt.SourceRef.RelationId);
          LContribObj.Add('origin', RelationshipOriginName(LEnt.SourceRef.Origin));
          LContribObj.Add('delta_milli', Max(1000, Min(3000, 1000 + Int64(LEnt.SourceRef.Link.Similarity1000) * 2)));
          LContribObj.Add('summary', Format('Measured similarity %d/1000 favors linked return', [LEnt.SourceRef.Link.Similarity1000]));
          LContribsArr.Add(LContribObj);
        end;
        LBrObj.Add('contributions', LContribsArr);
      end;
      LBridgesArr.Add(LBrObj);
    end;

    { Also expose the selected bar's Bass <-> Kit visible joint-pocket bridge.
      Finding 6c: Prefer runtime-recorded recorded_pockets (record_source='recorded_runtime')
      reopened directly without re-solving; fall back to NegotiateBassKitBarPocket
      (record_source='inspection_proposal') only for legacy jobs without recorded_pockets. }
    LRecPocketsArr := nil;
    if (LG.ResObj.Find('recorded_pockets') <> nil) and
       (LG.ResObj.Find('recorded_pockets').JSONType = jtArray) then
      LRecPocketsArr := LG.ResObj.Arrays['recorded_pockets']
    else if (LG.ModelMetaObj <> nil) and
            (LG.ModelMetaObj.Find('recorded_pockets') <> nil) and
            (LG.ModelMetaObj.Find('recorded_pockets').JSONType = jtArray) then
      LRecPocketsArr := LG.ModelMetaObj.Arrays['recorded_pockets'];

    LIntPocketsArr := nil;
    if (LG.ResObj.Find('recorded_pockets_intermediate') <> nil) and
       (LG.ResObj.Find('recorded_pockets_intermediate').JSONType = jtArray) then
      LIntPocketsArr := LG.ResObj.Arrays['recorded_pockets_intermediate']
    else if (LG.ModelMetaObj <> nil) and
            (LG.ModelMetaObj.Find('recorded_pockets_intermediate') <> nil) and
            (LG.ModelMetaObj.Find('recorded_pockets_intermediate').JSONType = jtArray) then
      LIntPocketsArr := LG.ModelMetaObj.Arrays['recorded_pockets_intermediate'];

    if LRecPocketsArr <> nil then
      Result.Add('recorded_pockets', LRecPocketsArr.Clone);
    if LIntPocketsArr <> nil then
      Result.Add('recorded_pockets_intermediate', LIntPocketsArr.Clone);

    LRecGrooveIdx := -1;
    LPrevGrooveIdx := -1;
    LPinGrooveIdx := -1;
    if (LProdObj <> nil) and (LProdObj.Find('bars') <> nil) and (LProdObj.Find('bars').JSONType = jtArray) then
    begin
      LProdBarsArr := LProdObj.Arrays['bars'];
      if (LSelBar > 0) and (LSelBar - 1 < LProdBarsArr.Count) and (LProdBarsArr[LSelBar - 1].JSONType = jtObject) then
        LPrevGrooveIdx := LProdBarsArr.Objects[LSelBar - 1].Get('groove_pattern_index', -1);
      if (LSelBar >= 0) and (LSelBar < LProdBarsArr.Count) and (LProdBarsArr[LSelBar].JSONType = jtObject) then
      begin
        LRecGrooveIdx := LProdBarsArr.Objects[LSelBar].Get('groove_pattern_index', -1);
        if LProdBarsArr.Objects[LSelBar].Get('pinned', False) then
          LPinGrooveIdx := LRecGrooveIdx;
      end;
    end;

    LRecPocketObj := nil;
    if LRecPocketsArr <> nil then
      for K := 0 to LRecPocketsArr.Count - 1 do
        if (LRecPocketsArr[K].JSONType = jtObject) and
           (LRecPocketsArr.Objects[K].Get('bar_index', -1) = LSelBar) then
        begin
          LRecPocketObj := LRecPocketsArr.Objects[K];
          Break;
        end;

    LIntPocketObj := nil;
    if LIntPocketsArr <> nil then
      for K := 0 to LIntPocketsArr.Count - 1 do
        if (LIntPocketsArr[K].JSONType = jtObject) and
           (LIntPocketsArr.Objects[K].Get('bar_index', -1) = LSelBar) then
        begin
          LIntPocketObj := LIntPocketsArr.Objects[K];
          Break;
        end;

    if LRecPocketObj <> nil then
    begin
      LRecPocketGroove := LRecPocketObj.Get('chosen_groove_index', LRecGrooveIdx);
      LPocketStage := Trim(LRecPocketObj.Get('stage', 'final_runtime'));
      LRevisedPass := Trim(LRecPocketObj.Get('revised_by_pass', ''));
      LRevReason := Trim(LRecPocketObj.Get('revision_reason', ''));
      LRecSrc := Trim(LRecPocketObj.Get('record_source', 'recorded_runtime'));
      { Honest legacy guard: if an older job persisted a pre-evolution pocket
        that disagrees with final production_graph, never claim it is final! }
      if (LRecGrooveIdx >= 0) and (LRecPocketGroove <> LRecGrooveIdx) then
      begin
        LPocketStage := 'pre_evolution_stale';
        LRecSrc := 'recorded_intermediate';
        if LRevReason = '' then
          LRevReason := Format('Legacy pre-evolution pocket gp_%d differs from final production gp_%d',
            [LRecPocketGroove, LRecGrooveIdx]);
      end;
      LBrObj := TJSONObject.Create;
      LBrObj.Add('bridge_id', LRecPocketObj.Get('bridge_id', Format('br_bass_kit_b%d', [LSelBar])));
      LBrObj.Add('kind', 'bass_kit_pocket');
      LBrObj.Add('label', Format('Bar %d Bass <-> Kit Pocket', [LSelBar + 1]));
      LBrObj.Add('from_graph', 'bass');
      LBrObj.Add('from_port', 'pickup_options');
      LBrObj.Add('from_role', 'bass');
      LBrObj.Add('to_graph', 'percussion');
      LBrObj.Add('to_port', 'entry_options');
      LBrObj.Add('to_role', 'kit');
      LBrObj.Add('phrase_index', LSelBar div 2);
      LBrObj.Add('start_bar', LSelBar);
      LBrObj.Add('end_bar', LSelBar);
      LBrObj.Add('relation_id', LRecPocketObj.Get('relation_id',
        Format('bass_kit:bar%d:gp%d', [LSelBar, LRecPocketGroove])));
      LBrObj.Add('origin', LRecPocketObj.Get('origin', 'measured_source'));
      LBrObj.Add('record_source', LRecSrc);
      LBrObj.Add('stage', LPocketStage);
      LBrObj.Add('revised_by_pass', LRevisedPass);
      LBrObj.Add('revision_reason', LRevReason);
      LBrObj.Add('prior_groove_index', LRecPocketObj.Get('prior_groove_index', -1));
      LBrObj.Add('outcome', 'active_pocket');
      LBrObj.Add('enabled', LRecPocketObj.Get('enabled', LGlobalBridgeEnabled));
      LBrObj.Add('bridge_muted', LRecPocketObj.Get('bridge_muted', False));
      LBrObj.Add('was_pinned', LRecPocketObj.Get('was_pinned', False));
      LBrObj.Add('recorded_groove_index', LRecGrooveIdx);
      LBrObj.Add('chosen_groove_index', LRecPocketGroove);
      LBrObj.Add('chosen_bass_mode', LRecPocketObj.Get('chosen_bass_mode', ''));
      LBrObj.Add('shared_accent_steps', LRecPocketObj.Get('shared_accent_steps', 0));
      LBrObj.Add('used_transition_support', LRecPocketObj.Get('used_transition_support', False));
      if LIntPocketObj <> nil then
        LBrObj.Add('intermediate_pocket', LIntPocketObj.Clone);
      if (LRecPocketObj.Find('alternatives') <> nil) and (LRecPocketObj.Find('alternatives').JSONType = jtArray) then
        LBrObj.Add('alternatives', LRecPocketObj.Arrays['alternatives'].Clone)
      else
        LBrObj.Add('alternatives', TJSONArray.Create);
      if (LRecPocketObj.Find('contributions') <> nil) and (LRecPocketObj.Find('contributions').JSONType = jtArray) then
        LBrObj.Add('contributions', LRecPocketObj.Arrays['contributions'].Clone)
      else
        LBrObj.Add('contributions', TJSONArray.Create);
      LBridgesArr.Add(LBrObj);
    end
    else if (LG.ResObj.Find('learned_style') <> nil) and (LG.ResObj.Find('learned_style').JSONType = jtObject) and
            (LG.ResObj.Objects['learned_style'].Find('production_corpus') <> nil) then
    begin
      LCorp := DecodeLearnedProductionCorpus(LG.ResObj.Objects['learned_style'].Find('production_corpus'));
      if LCorp.Valid and LCorp.HasLearnedGroove and (Length(LCorp.DrumPatterns) > 0) then
      begin
        LBkDec := NegotiateBassKitBarPocket(LSelBar, LPrevGrooveIdx, LCorp, False, False, LPinGrooveIdx, 2026);
        if (LBkDec.Status = nsSolved) and (LBkDec.ChosenGrooveIndex >= 0) then
        begin
          LBrObj := TJSONObject.Create;
          LBrObj.Add('bridge_id', LBkDec.Bridge.BridgeId);
          LBrObj.Add('kind', 'bass_kit_pocket');
          { Consistent 1-based UI bar label }
          LBrObj.Add('label', Format('Bar %d Bass <-> Kit Pocket', [LSelBar + 1]));
          LBrObj.Add('from_graph', 'bass');
          LBrObj.Add('from_port', 'pickup_options');
          LBrObj.Add('from_role', 'bass');
          LBrObj.Add('to_graph', 'percussion');
          LBrObj.Add('to_port', 'entry_options');
          LBrObj.Add('to_role', 'kit');
          LBrObj.Add('phrase_index', LSelBar div 2);
          LBrObj.Add('start_bar', LSelBar);
          LBrObj.Add('end_bar', LSelBar);
          LBrObj.Add('relation_id', Format('bass_kit:bar%d:gp%d',
            [LSelBar, IfThen(LRecGrooveIdx >= 0, LRecGrooveIdx, LBkDec.ChosenGrooveIndex)]));
          LBrObj.Add('origin', 'measured_source');
          LBrObj.Add('record_source', 'inspection_proposal');
          LBrObj.Add('outcome', IfThen((LRecGrooveIdx >= 0) and (LRecGrooveIdx <> LBkDec.ChosenGrooveIndex),
            'proposal_differs_from_recorded', 'active_pocket'));
          LBrObj.Add('enabled', LGlobalBridgeEnabled);
          LBrObj.Add('bridge_muted', False);
          LBrObj.Add('recorded_groove_index', LRecGrooveIdx);
          LBrObj.Add('proposed_groove_index', LBkDec.ChosenGrooveIndex);
          LBrObj.Add('chosen_groove_index', IfThen(LRecGrooveIdx >= 0, LRecGrooveIdx, LBkDec.ChosenGrooveIndex));
          LBrObj.Add('chosen_bass_mode', LBkDec.ChosenBassMode);
          LBrObj.Add('shared_accent_steps', LBkDec.SharedAccentSteps);
          LBrObj.Add('used_transition_support', LBkDec.UsedTransitionSupport);
          LContribsArr := TJSONArray.Create;
          for I := 0 to High(LBkDec.KitTrace.FinalEvaluation.Candidates) do
            if LBkDec.KitTrace.FinalEvaluation.Candidates[I].CandidateKey = LBkDec.KitTrace.ChosenCandidateKey then
            begin
              for J := 0 to High(LBkDec.KitTrace.FinalEvaluation.Candidates[I].Contributions) do
              begin
                LCntb := LBkDec.KitTrace.FinalEvaluation.Candidates[I].Contributions[J];
                LContribObj := TJSONObject.Create;
                LContribObj.Add('behavior_id', LCntb.BehaviorId);
                LContribObj.Add('evidence_id', LCntb.EvidenceId);
                LContribObj.Add('origin', RelationshipOriginName(LCntb.Origin));
                LContribObj.Add('delta_milli', LCntb.EffectiveDeltaMilli);
                LContribObj.Add('summary', Format('%s (%s%d milli)',
                  [LCntb.BehaviorId, IfThen(LCntb.EffectiveDeltaMilli >= 0, '+', ''), LCntb.EffectiveDeltaMilli]));
                LContribsArr.Add(LContribObj);
              end;
              Break;
            end;
          LBrObj.Add('contributions', LContribsArr);
          LBridgesArr.Add(LBrObj);
        end;
      end;
    end;
    Result.Add('bridges', LBridgesArr);
  except
    FreeAndNil(Result);
    FreeLoadedJobGraph(LG);
    raise;
  end;
  FreeLoadedJobGraph(LG);
end;

function TranslateScriptToRelationshipDirectives(
  const AScript: TWfcEditScript): TRelationshipDirectives;
var
  I, N: Integer;
  D: TWfcEditDirective;
  R: TRelationshipDirective;
begin
  Result := nil;
  for I := 0 to High(AScript.Directives) do
  begin
    D := AScript.Directives[I];
    if not (D.Kind in [wdkRelationAnswer, wdkRestBeforeAnswer]) then Continue;
    R := DefaultRelationshipDirective;
    if D.Kind = wdkRestBeforeAnswer then
      R.Kind := rdkRestBeforeAnswer
    else
      R.Kind := rdkAnswerReturn;
    R.Strength := D.Strength;
    R.RelationId := D.RelationId;
    R.RoleName := LowerCase(Trim(D.RoleOrProvider));
    R.PhraseIndex := D.PhraseIndex;
    R.StartBar := D.StartBar;
    R.EndBar := D.EndBar;
    if (D.StartCell >= 0) and (D.EndCell >= D.StartCell) then
    begin
      R.HasCellBounds := True;
      R.StartCell := D.StartCell;
      R.EndCell := D.EndCell;
    end;
    R.PreAnswerRestSteps := Max(1, Min(4, D.PreAnswerRestSteps));
    R.Weight := Max(1, Min(64, D.Weight));
    R.Origin := D.Origin;
    R.LabelText := D.LabelText;
    N := Length(Result);
    SetLength(Result, N + 1);
    Result[N] := R;
  end;
end;

function IsolatedSeamHasLegalRest(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String; const ACellStates: TWfcCellStateMatrix;
  const ARoleOrProvider: String; const AStartCell, AEndCell, ATotalCells: Integer): Boolean;
var
  LProvs: TIntegerDynArray;
  I, LProvIdx, S, LTokIdx, LPrevSt, LNextSt: Integer;
  LModel: TWfcSequenceModel;
  LHasPrev, LHasNext, LOkPrev, LOkNext: Boolean;
begin
  Result := True;
  if (Length(AModels) = 0) or (AStartCell > AEndCell) then Exit;
  LProvs := ResolveWfcProviderIndices(ARoleOrProvider, AModelLabels);
  if Length(LProvs) = 0 then Exit;
  for I := 0 to High(LProvs) do
  begin
    LProvIdx := LProvs[I];
    if (LProvIdx < 0) or (LProvIdx > High(AModels)) or (AModels[LProvIdx] = nil) then Continue;
    LModel := AModels[LProvIdx];
    LPrevSt := -1;
    LNextSt := -1;
    if LProvIdx <= High(ACellStates) then
    begin
      if (AStartCell > 0) and (AStartCell - 1 <= High(ACellStates[LProvIdx])) then
        LPrevSt := ACellStates[LProvIdx][AStartCell - 1];
      if (AEndCell + 1 < ATotalCells) and (AEndCell + 1 <= High(ACellStates[LProvIdx])) then
        LNextSt := ACellStates[LProvIdx][AEndCell + 1];
    end;
    LHasPrev := (LPrevSt >= 0) and (LPrevSt < LModel.StateCount);
    LHasNext := (LNextSt >= 0) and (LNextSt < LModel.StateCount);
    Result := False;
    for S := 0 to LModel.StateCount - 1 do
    begin
      LTokIdx := LModel.StateEmittedTokenIndexAt(S);
      if (LTokIdx < 0) or (LTokIdx >= LModel.PublicTokenCount) then Continue;
      if not IsWfcTokenRest(AModelLabels[LProvIdx], String(LModel.PublicTokenAt(LTokIdx))) then Continue;
      LOkPrev := (not LHasPrev) or LModel.StatesCompatible(LPrevSt, S);
      LOkNext := (not LHasNext) or LModel.StatesCompatible(S, LNextSt);
      if LOkPrev and LOkNext then
      begin
        Result := True;
        Break;
      end;
    end;
    if not Result then Exit(False);
  end;
end;

function ExtractPhraseReplyRelationId(const ARepObj: TJSONObject;
  out AFirstStep, ASecondStep, ASpan: Integer): String;
var
  LExObj, LLinkObj: TJSONObject;
  LSrcId: String;
  LSr: Integer;
  LF1, LF2: Int64;
begin
  Result := '';
  AFirstStep := -1;
  ASecondStep := -1;
  ASpan := 0;
  if (ARepObj = nil) or (ARepObj.Find('example') = nil) or
     (ARepObj.Find('example').JSONType <> jtObject) then Exit;
  LExObj := ARepObj.Objects['example'];
  if (LExObj.Find('reply_link') = nil) or
     (LExObj.Find('reply_link').JSONType <> jtObject) then Exit;
  LLinkObj := LExObj.Objects['reply_link'];
  AFirstStep := LLinkObj.Get('first_step', -1);
  ASecondStep := LLinkObj.Get('second_step', -1);
  ASpan := LLinkObj.Get('steps', LLinkObj.Get('span', 0));
  LSrcId := LExObj.Get('source_id', '');
  LSr := LExObj.Get('sample_rate', 48000);
  LF1 := LExObj.Get('first_frame', Int64(0));
  LF2 := LExObj.Get('end_frame', Int64(0));
  if (AFirstStep >= 0) and (ASecondStep >= 0) and (ASpan > 0) then
    Result := MakeSourceRelationId(mrkCallAnswer, LSrcId, LSr, LF1, LF2,
      AFirstStep, ASecondStep, ASpan);
end;

function ResolveRelationshipDirectiveSpansChecked(const AResObj: TJSONObject;
  var AScript: TWfcEditScript;
  const AStepsPerBar: Integer; const ATotalCells: Integer;
  const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ACellStates: TWfcCellStateMatrix): TResolvedRelationshipSpansReport;
var
  LPhrasesArr: TJSONArray;
  LPObj, LRepObj: TJSONObject;
  I, P, LStepBar, LMaxCells, LFirstStep, LAnsStep, LSpan, LRestSteps: Integer;
  LPhrNum, LPhrSBar, LPhrEBar, LAnsGlobalCell: Integer;
  LAuthS, LAuthE, LDerS, LDerE, LIntS, LIntE, LSeamS, LSeamE: Integer;
  LOut, N, LPad: Integer;
  LFoundAny, LLinkActive, LOutOfRangeScope: Boolean;
  LPhRelId, LMissReason, LScopeText, LRoleLower: String;
  LMotifsBank: TLearnedMotifBank;
  LHasMotifsBank: Boolean;
  LSlotIdx, LExI, LAnsCellS, LAnsCellE: Integer;
  LExLink: TReplyLink;
  LCandRelId: String;
  LMatchedEx: Boolean;
  LFiltered: TWfcEditDirectives;
  LDir, LResolvedDir, LSeamDir, LAnsDir, LOtherDir: TWfcEditDirective;
  LSkip: TSkippedRelationshipDirective;
  LHard: TWfcHardContradiction;
  LA, LB, LOtherS, LOtherE, LOvS, LOvE: Integer;
  LOtherRole: String;
  LOtherForcesRest, LOtherForbidsAnswer: Boolean;
  procedure PushDir(const AD: TWfcEditDirective);
  begin
    if LOut >= Length(LFiltered) then
      SetLength(LFiltered, Max(8, Length(LFiltered) * 2));
    LFiltered[LOut] := AD;
    Inc(LOut);
  end;
begin
  Result := Default(TResolvedRelationshipSpansReport);
  if (AResObj = nil) or (Length(AScript.Directives) = 0) then Exit;
  LStepBar := Max(1, AStepsPerBar);
  LMaxCells := ATotalCells;
  if (LMaxCells <= 0) and (AResObj.Find('decisions') <> nil) and
     (AResObj.Find('decisions').JSONType = jtObject) then
    LMaxCells := Integer(AResObj.Objects['decisions'].Get('cells', Int64(0)));

  LPhrasesArr := nil;
  if (AResObj.Find('phrase_graph') <> nil) and (AResObj.Find('phrase_graph').JSONType = jtObject) and
     (AResObj.Objects['phrase_graph'].Find('phrases') <> nil) and
     (AResObj.Objects['phrase_graph'].Find('phrases').JSONType = jtArray) then
    LPhrasesArr := AResObj.Objects['phrase_graph'].Arrays['phrases'];

  LMotifsBank := Default(TLearnedMotifBank);
  LHasMotifsBank := False;
  if (AResObj.Find('learned_style') <> nil) and (AResObj.Find('learned_style').JSONType = jtObject) and
     (AResObj.Objects['learned_style'].Find('motif_bank') <> nil) then
  begin
    LMotifsBank := DecodeLearnedMotifBank(AResObj.Objects['learned_style'].Find('motif_bank'));
    LHasMotifsBank := Length(LMotifsBank.Motifs) > 0;
  end;

  SetLength(LFiltered, Length(AScript.Directives) * 2);
  LOut := 0;

  for I := 0 to High(AScript.Directives) do
  begin
    LDir := AScript.Directives[I];

    if LDir.Kind = wdkRestBeforeAnswer then
    begin
      { Compute caller's authorized cell span BEFORE touching LDir.
        NEVER skip conditional matching when StartCell >= 0! }
      if (LDir.StartCell >= 0) and (LDir.EndCell >= LDir.StartCell) then
      begin
        LAuthS := LDir.StartCell;
        LAuthE := LDir.EndCell;
        LScopeText := Format('cells %d..%d', [LAuthS, LAuthE]);
      end
      else if (LDir.StartBar >= 0) and (LDir.EndBar >= LDir.StartBar) then
      begin
        LAuthS := LDir.StartBar * LStepBar;
        LAuthE := (LDir.EndBar + 1) * LStepBar - 1;
        LScopeText := Format('bars %d..%d (cells %d..%d)', [LDir.StartBar, LDir.EndBar, LAuthS, LAuthE]);
      end
      else if LDir.PhraseIndex >= 0 then
      begin
        LAuthS := LDir.PhraseIndex * 16;
        LAuthE := LDir.PhraseIndex * 16 + 15;
        LScopeText := Format('phrase %d (cells %d..%d)', [LDir.PhraseIndex, LAuthS, LAuthE]);
      end
      else
      begin
        LAuthS := 0;
        if LMaxCells > 0 then LAuthE := LMaxCells - 1 else LAuthE := 4095;
        LScopeText := 'whole take';
      end;
      if LMaxCells > 0 then
      begin
        LAuthS := Max(0, Min(LMaxCells - 1, LAuthS));
        LAuthE := Max(0, Min(LMaxCells - 1, LAuthE));
      end;

      LFoundAny := False;
      LMissReason := '';

      if LPhrasesArr <> nil then
      begin
        for P := 0 to LPhrasesArr.Count - 1 do
        begin
          if LPhrasesArr[P].JSONType <> jtObject then Continue;
          LPObj := LPhrasesArr.Objects[P];
          LPhrNum := LPObj.Get('phrase', P);
          LPhrSBar := LPObj.Get('start_bar', LPhrNum * 2);
          LPhrEBar := LPObj.Get('end_bar', LPhrNum * 2 + 1);

          if (LDir.PhraseIndex >= 0) and (LPhrNum <> LDir.PhraseIndex) then Continue;
          if (LPObj.Find('reply') = nil) or (LPObj.Find('reply').JSONType <> jtObject) then Continue;
          LRepObj := LPObj.Objects['reply'];
          LLinkActive := (LowerCase(LRepObj.Get('link_choice', '')) = 'linked');
          if not LLinkActive then Continue;

          LPhRelId := ExtractPhraseReplyRelationId(LRepObj, LFirstStep, LAnsStep, LSpan);
          if LAnsStep < 0 then Continue;
          if (LDir.RelationId <> '') and (LDir.RelationId <> LPhRelId) then
          begin
            if LMissReason = '' then
              LMissReason := Format('Phrase %d linked relation "%s" does not match requested relation "%s"',
                [LPhrNum, LPhRelId, LDir.RelationId]);
            Continue;
          end;

          LRestSteps := Max(1, Min(4, LDir.PreAnswerRestSteps));
          LAnsGlobalCell := LPhrNum * 16 + LAnsStep;
          if LAnsGlobalCell <= 0 then
          begin
            if LMissReason = '' then
              LMissReason := Format('Linked answer at phrase %d step 0 has no preceding step', [LPhrNum]);
            Continue;
          end;
          LDerS := Max(0, LAnsGlobalCell - LRestSteps);
          LDerE := LAnsGlobalCell - 1;

          { Strictly intersect derived pre-answer rest cells with caller bounds }
          LIntS := Max(LDerS, LAuthS);
          LIntE := Min(LDerE, LAuthE);
          if LIntE < LIntS then
          begin
            LMissReason := Format('Derived pre-answer rest cells %d..%d (phrase %d) lie outside caller scope %s',
              [LDerS, LDerE, LPhrNum, LScopeText]);
            Continue;
          end;

          LResolvedDir := LDir;
          LResolvedDir.StartBar := -1;
          LResolvedDir.EndBar := -1;
          LResolvedDir.StartCell := LIntS;
          LResolvedDir.EndCell := LIntE;
          LResolvedDir.PhraseIndex := LPhrNum;
          if LResolvedDir.RelationId = '' then
            LResolvedDir.RelationId := LPhRelId;
          PushDir(LResolvedDir);
          LFoundAny := True;
          Inc(Result.MatchedCount);

          { Legal seam widening: if the isolated pre-answer cell is sandwiched
            between held neighbors (0 legal rest tokens), widen the co-solved
            window strictly inside BOTH caller bounds [LAuthS..LAuthE] AND the
            phrase's bar bounds so WFC can solve a legal release->rest->reentry! }
          if (Length(AModels) > 0) and
             (not IsolatedSeamHasLegalRest(AModels, AModelLabels, ACellStates,
                    LDir.RoleOrProvider, LIntS, LIntE, LMaxCells)) then
          begin
            for LPad := 1 to 2 do
            begin
              LSeamS := Max(LAuthS, Max(LPhrSBar * LStepBar, LIntS - LPad));
              LSeamE := Min(LAuthE, Min((LPhrEBar + 1) * LStepBar - 1, LIntE + LPad));
              if (LSeamS < LIntS) or (LSeamE > LIntE) then
              begin
                LSeamDir := DefaultWfcEditDirective;
                LSeamDir.Strength := wcsPrefer;
                LSeamDir.Kind := wdkDensity;
                LSeamDir.Density := wddAny;
                LSeamDir.RoleOrProvider := LDir.RoleOrProvider;
                LSeamDir.StartCell := LSeamS;
                LSeamDir.EndCell := LSeamE;
                LSeamDir.PhraseIndex := LPhrNum;
                LSeamDir.Origin := 'seam_release';
                LSeamDir.LabelText := Format('seam_release_%s_c%d_%d',
                  [LDir.RoleOrProvider, LSeamS, LSeamE]);
                PushDir(LSeamDir);
                Inc(Result.WidenedSeamsCount);
                Break;
              end;
            end;
          end;
        end;
      end;

      if not LFoundAny then
      begin
        if LMissReason = '' then
        begin
          if LDir.RelationId <> '' then
            LMissReason := Format('No active linked answer matched relation "%s" inside %s',
              [LDir.RelationId, LScopeText])
          else
            LMissReason := Format('No active linked answer found inside %s', [LScopeText]);
        end;
        if LDir.Strength in [wcsRequire, wcsLock] then
        begin
          LHard := Default(TWfcHardContradiction);
          LHard.CellIndex := LAuthS;
          LHard.BarIndex := LAuthS div LStepBar;
          LHard.ProviderKey := LDir.RoleOrProvider;
          LHard.PassName := 'Conditional Rest-Before-Answer Bridge';
          LHard.Reason := Format('Required directive "%s" cannot be satisfied: %s',
            [LDir.LabelText, LMissReason]);
          LHard.SuggestedRelaxation := 'Downgrade require/lock to prefer or target a bar/phrase containing an active linked answer';
          SetLength(LHard.ConflictingRules, 1);
          LHard.ConflictingRules[0] := LDir.LabelText;
          SetLength(LHard.ConflictingOrigins, 1);
          LHard.ConflictingOrigins[0] := LDir.Origin;
          N := Length(Result.HardFailures);
          SetLength(Result.HardFailures, N + 1);
          Result.HardFailures[N] := LHard;
        end
        else
        begin
          LSkip := Default(TSkippedRelationshipDirective);
          LSkip.LabelText := LDir.LabelText;
          LSkip.Kind := WfcDirectiveKindName(LDir.Kind);
          LSkip.Strength := WfcConstraintStrengthName(LDir.Strength);
          LSkip.Role := LDir.RoleOrProvider;
          LSkip.RelationId := LDir.RelationId;
          LSkip.Reason := LMissReason;
          N := Length(Result.SkippedDirectives);
          SetLength(Result.SkippedDirectives, N + 1);
          Result.SkippedDirectives[N] := LSkip;
        end;
      end;
      Continue;
    end;

    if LDir.Kind = wdkRelationAnswer then
    begin
      { Strict occurrence, role, RelationId, and exact answer-cell resolution
        for wdkRelationAnswer (matching wdkRestBeforeAnswer discipline 1:1):
        - Rejects/skips mismatched roles (e.g. bass) without arming Lead.
        - Rejects/skips out-of-range phrases (e.g. phrase 99) and missing IDs.
        - Requires caller bounds [LAuthS..LAuthE] to cover the exact answer
          gesture [LAnsCellS..LAnsCellE] (cells 48..48 never silently expands
          to answer cells 60..62!). }
      LRoleLower := LowerCase(Trim(LDir.RoleOrProvider));
      LOutOfRangeScope := False;
      if (LDir.StartCell >= 0) and (LDir.EndCell >= LDir.StartCell) then
      begin
        LAuthS := LDir.StartCell;
        LAuthE := LDir.EndCell;
        LScopeText := Format('cells %d..%d', [LAuthS, LAuthE]);
        if (LMaxCells > 0) and (LAuthS >= LMaxCells) then LOutOfRangeScope := True;
      end
      else if (LDir.StartBar >= 0) and (LDir.EndBar >= LDir.StartBar) then
      begin
        LAuthS := LDir.StartBar * LStepBar;
        LAuthE := (LDir.EndBar + 1) * LStepBar - 1;
        LScopeText := Format('bars %d..%d (cells %d..%d)', [LDir.StartBar, LDir.EndBar, LAuthS, LAuthE]);
        if (LMaxCells > 0) and (LAuthS >= LMaxCells) then LOutOfRangeScope := True;
      end
      else if LDir.PhraseIndex >= 0 then
      begin
        LAuthS := LDir.PhraseIndex * 16;
        LAuthE := LDir.PhraseIndex * 16 + 15;
        LScopeText := Format('phrase %d (cells %d..%d)', [LDir.PhraseIndex, LAuthS, LAuthE]);
        if (LMaxCells > 0) and (LAuthS >= LMaxCells) then LOutOfRangeScope := True;
      end
      else
      begin
        LAuthS := 0;
        if LMaxCells > 0 then LAuthE := LMaxCells - 1 else LAuthE := 4095;
        LScopeText := 'whole take';
      end;
      if (LDir.PhraseIndex >= 0) and (LMaxCells > 0) and (LDir.PhraseIndex * 16 >= LMaxCells) then
        LOutOfRangeScope := True;

      LFoundAny := False;
      LMissReason := '';

      if (LRoleLower <> '') and (LRoleLower <> 'lead') and (LRoleLower <> 'voice:lead') then
        LMissReason := Format('Answer relationship applies to lead, not role "%s"', [LDir.RoleOrProvider])
      else if LOutOfRangeScope then
        LMissReason := Format('Requested scope %s (phrase %d) lies outside take (%d cells)',
          [LScopeText, LDir.PhraseIndex, LMaxCells])
      else if LPhrasesArr <> nil then
      begin
        if LMaxCells > 0 then
        begin
          LAuthS := Max(0, Min(LMaxCells - 1, LAuthS));
          LAuthE := Max(0, Min(LMaxCells - 1, LAuthE));
        end;
        for P := 0 to LPhrasesArr.Count - 1 do
        begin
          if LPhrasesArr[P].JSONType <> jtObject then Continue;
          LPObj := LPhrasesArr.Objects[P];
          LPhrNum := LPObj.Get('phrase', P);
          if (LDir.PhraseIndex >= 0) and (LPhrNum <> LDir.PhraseIndex) then Continue;

          { Resolve supported answer link from phrase reply OR motif_bank slot }
          LMatchedEx := False;
          LPhRelId := '';
          LFirstStep := -1;
          LAnsStep := -1;
          LSpan := 0;

          if (LPObj.Find('reply') <> nil) and (LPObj.Find('reply').JSONType = jtObject) then
          begin
            LRepObj := LPObj.Objects['reply'];
            LCandRelId := ExtractPhraseReplyRelationId(LRepObj, LFirstStep, LAnsStep, LSpan);
            if (LAnsStep >= 0) and (LSpan > 0) then
            begin
              if (LDir.RelationId = '') or (LDir.RelationId = LCandRelId) then
              begin
                LPhRelId := LCandRelId;
                LMatchedEx := True;
              end
              else if LMissReason = '' then
                LMissReason := Format('Phrase %d relation "%s" does not match requested relation "%s"',
                  [LPhrNum, LCandRelId, LDir.RelationId]);
            end;
          end;

          if (not LMatchedEx) and LHasMotifsBank then
          begin
            LSlotIdx := LPObj.Get('motif_slot', -1);
            if (LSlotIdx >= 0) and (LSlotIdx <= High(LMotifsBank.Motifs)) then
              for LExI := 0 to LMotifsBank.Motifs[LSlotIdx].ExampleCount - 1 do
              begin
                LExLink := LMotifsBank.Motifs[LSlotIdx].Examples[LExI].ReplyLink;
                if (LExLink.Span <= 0) or (LExLink.Second < 0) then Continue;
                LCandRelId := MakeSourceRelationId(mrkCallAnswer,
                  LMotifsBank.Motifs[LSlotIdx].Examples[LExI].SourceId,
                  LMotifsBank.Motifs[LSlotIdx].Examples[LExI].SampleRate,
                  LMotifsBank.Motifs[LSlotIdx].Examples[LExI].FirstFrame,
                  LMotifsBank.Motifs[LSlotIdx].Examples[LExI].EndFrame,
                  LExLink.First, LExLink.Second, LExLink.Span);
                if (LDir.RelationId = '') or (LDir.RelationId = LCandRelId) then
                begin
                  LFirstStep := LExLink.First;
                  LAnsStep := LExLink.Second;
                  LSpan := LExLink.Span;
                  LPhRelId := LCandRelId;
                  LMatchedEx := True;
                  Break;
                end;
              end;
          end;

          if not LMatchedEx then Continue;

          LAnsCellS := LPhrNum * 16 + LAnsStep;
          LAnsCellE := LAnsCellS + LSpan - 1;
          if (LMaxCells > 0) and (LAnsCellS >= LMaxCells) then Continue;
          if LMaxCells > 0 then LAnsCellE := Min(LMaxCells - 1, LAnsCellE);

          if (LAuthE < LAnsCellS) or (LAuthS > LAnsCellE) then
          begin
            LMissReason := Format('Answer cells %d..%d (phrase %d) lie outside caller scope %s',
              [LAnsCellS, LAnsCellE, LPhrNum, LScopeText]);
            Continue;
          end;
          if (LAuthS > LAnsCellS) or (LAuthE < LAnsCellE) then
          begin
            LMissReason := Format('Answer cells %d..%d (phrase %d) are only partially inside caller scope %s; expand scope to include %d..%d',
              [LAnsCellS, LAnsCellE, LPhrNum, LScopeText, LAnsCellS, LAnsCellE]);
            Continue;
          end;

          LResolvedDir := LDir;
          if LRoleLower = '' then LResolvedDir.RoleOrProvider := 'lead';
          LResolvedDir.StartBar := -1;
          LResolvedDir.EndBar := -1;
          LResolvedDir.StartCell := LAnsCellS;
          LResolvedDir.EndCell := LAnsCellE;
          LResolvedDir.PhraseIndex := LPhrNum;
          if LResolvedDir.RelationId = '' then
            LResolvedDir.RelationId := LPhRelId;
          PushDir(LResolvedDir);
          LFoundAny := True;
          Inc(Result.MatchedCount);
        end;
      end;

      if not LFoundAny then
      begin
        if LMissReason = '' then
        begin
          if LDir.RelationId <> '' then
            LMissReason := Format('No supported answer occurrence matched relation "%s" inside %s',
              [LDir.RelationId, LScopeText])
          else
            LMissReason := Format('No supported answer occurrence found inside %s', [LScopeText]);
        end;
        if LDir.Strength in [wcsRequire, wcsLock] then
        begin
          LHard := Default(TWfcHardContradiction);
          LHard.CellIndex := Max(0, LAuthS);
          LHard.BarIndex := Max(0, LAuthS) div LStepBar;
          LHard.ProviderKey := LDir.RoleOrProvider;
          LHard.PassName := 'Phrase <-> Arrangement Answer Bridge';
          LHard.Reason := Format('Required directive "%s" cannot be satisfied: %s',
            [LDir.LabelText, LMissReason]);
          LHard.SuggestedRelaxation := 'Target a phrase/bar range covering a supported call->answer occurrence, fix role/relation_id, or soften require to prefer';
          SetLength(LHard.ConflictingRules, 1);
          LHard.ConflictingRules[0] := LDir.LabelText;
          SetLength(LHard.ConflictingOrigins, 1);
          LHard.ConflictingOrigins[0] := LDir.Origin;
          N := Length(Result.HardFailures);
          SetLength(Result.HardFailures, N + 1);
          Result.HardFailures[N] := LHard;
        end
        else
        begin
          LSkip := Default(TSkippedRelationshipDirective);
          LSkip.LabelText := LDir.LabelText;
          LSkip.Kind := WfcDirectiveKindName(LDir.Kind);
          LSkip.Strength := WfcConstraintStrengthName(LDir.Strength);
          LSkip.Role := LDir.RoleOrProvider;
          LSkip.RelationId := LDir.RelationId;
          LSkip.Reason := LMissReason;
          N := Length(Result.SkippedDirectives);
          SetLength(Result.SkippedDirectives, N + 1);
          Result.SkippedDirectives[N] := LSkip;
        end;
      end;
      Continue;
    end;

    PushDir(LDir);
  end;

  SetLength(LFiltered, LOut);

  { Phase B6: pre-queue joint-domain conflict detection between hard required
    wdkRelationAnswer gestures and overlapping hard rest / forbid constraints
    on the same role (lead) and exact answer cells! }
  for LA := 0 to High(LFiltered) do
  begin
    LAnsDir := LFiltered[LA];
    if (LAnsDir.Kind <> wdkRelationAnswer) or
       (not (LAnsDir.Strength in [wcsRequire, wcsLock])) or
       (LAnsDir.StartCell < 0) or (LAnsDir.EndCell < LAnsDir.StartCell) then
      Continue;

    for LB := 0 to High(LFiltered) do
    begin
      if LA = LB then Continue;
      LOtherDir := LFiltered[LB];
      if not (LOtherDir.Strength in [wcsRequire, wcsLock, wcsForbid]) then Continue;

      LOtherRole := LowerCase(Trim(LOtherDir.RoleOrProvider));
      if (LOtherRole <> '') and (LOtherRole <> 'lead') and (LOtherRole <> 'voice:lead') then
        Continue;

      LOtherForcesRest :=
        ((LOtherDir.Strength in [wcsRequire, wcsLock]) and
         (LOtherDir.Kind = wdkDensity) and (LOtherDir.Density = wddRest)) or
        ((LOtherDir.Strength in [wcsRequire, wcsLock]) and
         (LOtherDir.Kind = wdkRestBeforeAnswer));
      LOtherForbidsAnswer :=
        (LOtherDir.Kind = wdkRelationAnswer) and (LOtherDir.Strength = wcsForbid) and
        ((LOtherDir.RelationId = '') or (LAnsDir.RelationId = '') or
         (LOtherDir.RelationId = LAnsDir.RelationId));
      if (not LOtherForcesRest) and (not LOtherForbidsAnswer) then Continue;

      if (LOtherDir.StartCell >= 0) and (LOtherDir.EndCell >= LOtherDir.StartCell) then
      begin
        LOtherS := LOtherDir.StartCell;
        LOtherE := LOtherDir.EndCell;
      end
      else if (LOtherDir.StartBar >= 0) and (LOtherDir.EndBar >= LOtherDir.StartBar) then
      begin
        LOtherS := LOtherDir.StartBar * LStepBar;
        LOtherE := (LOtherDir.EndBar + 1) * LStepBar - 1;
      end
      else if LOtherDir.PhraseIndex >= 0 then
      begin
        LOtherS := LOtherDir.PhraseIndex * 16;
        LOtherE := LOtherDir.PhraseIndex * 16 + 15;
      end
      else
      begin
        LOtherS := 0;
        if LMaxCells > 0 then LOtherE := LMaxCells - 1 else LOtherE := 4095;
      end;

      LOvS := Max(LAnsDir.StartCell, LOtherS);
      LOvE := Min(LAnsDir.EndCell, LOtherE);
      if LOvS <= LOvE then
      begin
        LHard := Default(TWfcHardContradiction);
        LHard.CellIndex := LOvS;
        LHard.BarIndex := LOvS div LStepBar;
        LHard.ProviderKey := 'voice:lead';
        LHard.PassName := 'Phrase <-> Lead Joint Domain';
        if LOtherForcesRest then
        begin
          LHard.Reason := Format(
            'Conflicting constraints on lead phrase %d (answer cells %d..%d): "%s" requires a sounding answer while "%s" requires rest over overlapping cells %d..%d',
            [LAnsDir.PhraseIndex, LAnsDir.StartCell, LAnsDir.EndCell,
             LAnsDir.LabelText, LOtherDir.LabelText, LOvS, LOvE]);
          LHard.SuggestedRelaxation := Format(
            'Remove or soften the rest constraint on lead cells %d..%d, move the rest outside cells %d..%d, or soften the required answer on phrase %d to prefer',
            [LOvS, LOvE, LAnsDir.StartCell, LAnsDir.EndCell, LAnsDir.PhraseIndex]);
        end
        else
        begin
          LHard.Reason := Format(
            'Conflicting constraints on lead phrase %d (cells %d..%d): "%s" requires the answer while "%s" forbids it over cells %d..%d',
            [LAnsDir.PhraseIndex, LAnsDir.StartCell, LAnsDir.EndCell,
             LAnsDir.LabelText, LOtherDir.LabelText, LOvS, LOvE]);
          LHard.SuggestedRelaxation := Format(
            'Remove either the require or forbid directive on lead phrase %d (cells %d..%d)',
            [LAnsDir.PhraseIndex, LOvS, LOvE]);
        end;
        SetLength(LHard.ConflictingRules, 2);
        LHard.ConflictingRules[0] := LAnsDir.LabelText;
        LHard.ConflictingRules[1] := LOtherDir.LabelText;
        SetLength(LHard.ConflictingOrigins, 2);
        LHard.ConflictingOrigins[0] := LAnsDir.Origin;
        LHard.ConflictingOrigins[1] := LOtherDir.Origin;
        N := Length(Result.HardFailures);
        SetLength(Result.HardFailures, N + 1);
        Result.HardFailures[N] := LHard;
      end;
    end;
  end;

  AScript.Directives := LFiltered;
end;

procedure ResolveRelationshipDirectiveSpans(const AResObj: TJSONObject;
  var AScript: TWfcEditScript);
var
  LEmptyModels: array of TWfcSequenceModel;
  LEmptyLabels: array of String;
  LEmptyStates: TWfcCellStateMatrix;
  LRep: TResolvedRelationshipSpansReport;
begin
  LEmptyModels := nil;
  LEmptyLabels := nil;
  LEmptyStates := nil;
  LRep := ResolveRelationshipDirectiveSpansChecked(
    AResObj, AScript, 8, 0, LEmptyModels, LEmptyLabels, LEmptyStates);
  if Length(LRep.HardFailures) > 0 then
    raise EAudio.Create(LRep.HardFailures[0].Reason);
end;

function EncodeSkippedDirectivesJSON(const ASkipped: TSkippedRelationshipDirectives): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(ASkipped) do
    Result.Add(TJSONObject.Create([
      'label', ASkipped[I].LabelText,
      'kind', ASkipped[I].Kind,
      'strength', ASkipped[I].Strength,
      'role', ASkipped[I].Role,
      'relation_id', ASkipped[I].RelationId,
      'reason', ASkipped[I].Reason]));
end;

function ReplyIntentName(const AIntent: TMotifReplyIntent): String;
begin
  case AIntent of
    mriPreferLinked:  Result := 'prefer_linked';
    mriRequireLinked: Result := 'require_linked';
    mriForbidLinked:  Result := 'forbid_linked';
    mriMuteBridge:    Result := 'mute_bridge';
  else
    Result := 'auto';
  end;
end;

function EvaluateStudioWfcEdit(const ACatalogRoot, AJobId: String;
  const ARequestObj: TJSONObject): TJSONObject;
var
  LG: TLoadedJobGraph;
  LScript: TWfcEditScript;
  LEval: TWfcEditEvaluation;
  LRelRes: TResolvedRelationshipSpansReport;
  LErr, LNegStatusStr: String;
  LSections: TJSONArray;
  LStartF, LEndF: Int64;
  I, J, LOrigDirCount, LSeedVal: Integer;
  LRelDirs: TRelationshipDirectives;
  LCompDirs: TCompositionDirections;
  LProd: TProductionPlan;
  LPhrase: TPhrasePlan;
  LMotifs: TLearnedMotifBank;
  LCorpus: TLearnedProductionCorpus;
  LOpPins: TProductionBarPins;
  LBarRanges: TBarFrameRanges;
  LBaseBpm: Double;
  LNegBundle: TReplyNegotiationBundle;
  LRelPrevArr, LHardArr, LConfRules, LConfOrigins: TJSONArray;
  LRelPrevObj, LContradObj, LStyleObj, LScriptEnc: TJSONObject;
  LHasRelAnswerDir: Boolean;
begin
  LoadJobGraphData(ACatalogRoot, AJobId, LG, True);
  Result := nil;
  try
    LSections := nil;
    if (LG.ResObj.Find('composition_sections') <> nil) and
       (LG.ResObj.Find('composition_sections').JSONType = jtArray) then
      LSections := LG.ResObj.Arrays['composition_sections']
    else if (LG.ModelMetaObj <> nil) and (LG.ModelMetaObj.Find('composition_sections') <> nil) and
            (LG.ModelMetaObj.Find('composition_sections').JSONType = jtArray) then
      LSections := LG.ModelMetaObj.Arrays['composition_sections'];

    if not DecodeWfcEditScriptJSON(ARequestObj, LSections, LScript, LErr) then
      raise EAudio.Create(LErr);
    LOrigDirCount := Length(LScript.Directives);
    LRelRes := ResolveRelationshipDirectiveSpansChecked(
      LG.ResObj, LScript, LG.StepsPerBar, LG.TotalCells,
      LG.Models, LG.Labels, LG.CellStates);

    { Hard failure from strict relationship span / RelationId / scope check }
    if Length(LRelRes.HardFailures) > 0 then
    begin
      LHardArr := TJSONArray.Create;
      for I := 0 to High(LRelRes.HardFailures) do
      begin
        LConfRules := TJSONArray.Create;
        for J := 0 to High(LRelRes.HardFailures[I].ConflictingRules) do
          LConfRules.Add(LRelRes.HardFailures[I].ConflictingRules[J]);
        LConfOrigins := TJSONArray.Create;
        for J := 0 to High(LRelRes.HardFailures[I].ConflictingOrigins) do
          LConfOrigins.Add(LRelRes.HardFailures[I].ConflictingOrigins[J]);
        LContradObj := TJSONObject.Create([
          'cell_index', LRelRes.HardFailures[I].CellIndex,
          'bar_index', LRelRes.HardFailures[I].BarIndex,
          'provider_key', LRelRes.HardFailures[I].ProviderKey,
          'pass_name', LRelRes.HardFailures[I].PassName,
          'reason', LRelRes.HardFailures[I].Reason,
          'suggested_relaxation', LRelRes.HardFailures[I].SuggestedRelaxation]);
        LContradObj.Add('conflicting_rules', LConfRules);
        LContradObj.Add('conflicting_origins', LConfOrigins);
        LHardArr.Add(LContradObj);
      end;
      Result := TJSONObject.Create([
        'format', StudioWfcEvaluateFormat,
        'job_id', AJobId,
        'valid', False,
        'no_op_conditional', False,
        'effective_rule_count', Length(LScript.Directives),
        'has_hard_contradiction', True,
        'has_soft_exceptions', False,
        'widened_seams_count', LRelRes.WidenedSeamsCount,
        'scope_error', LRelRes.HardFailures[0].Reason,
        'resolved_script', FormatWfcDirectionScript(LScript),
        'origin', LScript.Origin,
        'seed', LScript.Seed,
        'start_cell', -1,
        'end_cell', -1,
        'start_frame', Int64(0),
        'end_frame', Int64(0),
        'edit_harmony', False,
        'edit_rhythm', False,
        'armed_parts', TJSONArray.Create([False, False, False, False, False, False]),
        'affected_providers', TJSONArray.Create,
        'resolved_spans', TJSONArray.Create,
        'soft_exceptions', TJSONArray.Create,
        'hard_contradictions', LHardArr,
        'skipped_directives', EncodeSkippedDirectivesJSON(LRelRes.SkippedDirectives),
        'preview_cells', TJSONArray.Create,
        'relationship_preview', TJSONArray.Create]);
      FreeLoadedJobGraph(LG);
      Exit;
    end;

    if (LOrigDirCount > 0) and (Length(LScript.Directives) = 0) then
    begin
      LErr := 'Conditional relationship directive matched no active linked answer in the requested scope (no edit required)';
      if Length(LRelRes.SkippedDirectives) > 0 then
        LErr := LRelRes.SkippedDirectives[0].Reason;
      Result := TJSONObject.Create([
        'format', StudioWfcEvaluateFormat,
        'job_id', AJobId,
        'valid', False,
        'no_op_conditional', True,
        'effective_rule_count', 0,
        'has_hard_contradiction', False,
        'has_soft_exceptions', False,
        'widened_seams_count', LRelRes.WidenedSeamsCount,
        'scope_error', LErr,
        'resolved_script', FormatWfcDirectionScript(LScript),
        'origin', LScript.Origin,
        'seed', LScript.Seed,
        'start_cell', -1,
        'end_cell', -1,
        'start_frame', Int64(0),
        'end_frame', Int64(0),
        'edit_harmony', False,
        'edit_rhythm', False,
        'armed_parts', TJSONArray.Create([False, False, False, False, False, False]),
        'affected_providers', TJSONArray.Create,
        'resolved_spans', TJSONArray.Create,
        'soft_exceptions', TJSONArray.Create,
        'hard_contradictions', TJSONArray.Create,
        'skipped_directives', EncodeSkippedDirectivesJSON(LRelRes.SkippedDirectives),
        'preview_cells', TJSONArray.Create,
        'relationship_preview', TJSONArray.Create]);
      FreeLoadedJobGraph(LG);
      Exit;
    end;

    LEval := EvaluateWfcEditScript(LG.Models, LG.Labels, LG.CellTokens, LG.CellStates,
      LG.StepsPerBar, LG.TotalCells, LScript, LG.Policies);
    if LEval.ScopeError <> '' then
      raise EAudio.Create(LEval.ScopeError);

    LStartF := 0;
    LEndF := LG.MusicFrames;
    if (LG.TotalCells > 0) and (LEval.ResolvedStartCell >= 0) and
       (LEval.ResolvedStartCell < LG.TotalCells) then
      LStartF := LG.CellStartFrames[LEval.ResolvedStartCell];
    if (LG.TotalCells > 0) and (LEval.ResolvedEndCell >= 0) and
       (LEval.ResolvedEndCell < LG.TotalCells) then
      LEndF := LG.CellStartFrames[LEval.ResolvedEndCell] + LG.CellFrameCounts[LEval.ResolvedEndCell];
    if LEndF <= LStartF then LEndF := Min(LG.MusicFrames, LStartF + 1);

    Result := EncodeWfcEditEvaluationJSON(LEval, LScript, LStartF, LEndF);
    Result.Add('job_id', AJobId);
    Result.Add('widened_seams_count', LRelRes.WidenedSeamsCount);
    Result.Add('skipped_directives', EncodeSkippedDirectivesJSON(LRelRes.SkippedDirectives));
    LScriptEnc := EncodeWfcEditScriptJSON(LScript);
    try
      Result.Add('resolved_directives', LScriptEnc.Arrays['wfc_directives'].Clone);
    finally
      LScriptEnc.Free;
    end;

    { Evaluate relationship directives via the REAL NegotiatePhraseArrangementReplies
      bridge solver against the saved take's production_graph, phrase_graph, and
      learned motif_bank so Require Answer, Prefer Answer, Forbid, and Mute Bridge
      Preview share ONE authoritative WFC negotiation contract! }
    LRelDirs := TranslateScriptToRelationshipDirectives(LScript);
    LHasRelAnswerDir := False;
    for I := 0 to High(LRelDirs) do
      if LRelDirs[I].Kind = rdkAnswerReturn then LHasRelAnswerDir := True;

    LRelPrevArr := TJSONArray.Create;
    if Length(LRelDirs) > 0 then
    begin
      LProd := Default(TProductionPlan);
      LBarRanges := nil;
      LBaseBpm := 0.0;
      if (LG.ResObj.Find('production_graph') <> nil) and (LG.ResObj.Find('production_graph').JSONType = jtObject) then
        LProd := DecodeProductionFromJSON(LG.ResObj.Objects['production_graph'], LBarRanges, LBaseBpm);
      LPhrase := Default(TPhrasePlan);
      if (LG.ResObj.Find('phrase_graph') <> nil) and (LG.ResObj.Find('phrase_graph').JSONType = jtObject) then
        LPhrase := DecodePhraseFromJSON(LG.ResObj.Objects['phrase_graph']);
      LMotifs := Default(TLearnedMotifBank);
      LCorpus := DefaultLearnedProductionCorpus;
      if (LG.ResObj.Find('learned_style') <> nil) and (LG.ResObj.Find('learned_style').JSONType = jtObject) then
      begin
        LStyleObj := LG.ResObj.Objects['learned_style'];
        if LStyleObj.Find('motif_bank') <> nil then
          LMotifs := DecodeLearnedMotifBank(LStyleObj.Find('motif_bank'));
        if LStyleObj.Find('production_corpus') <> nil then
          LCorpus := DecodeLearnedProductionCorpus(LStyleObj.Find('production_corpus'));
      end;

      LOpPins := nil;
      for I := 0 to High(LProd.Bars) do
        if LProd.Bars[I].Pinned then
        begin
          J := Length(LOpPins);
          SetLength(LOpPins, J + 1);
          LOpPins[J] := Default(TProductionBarPin);
          LOpPins[J].BarIndex := LProd.Bars[I].BarIndex;
          LOpPins[J].ArcToken := ProductionArcToken(LProd.Bars[I].Arc);
        end;

      LCompDirs := DefaultCompositionDirections;
      LCompDirs.RelationshipDirectives := LRelDirs;
      LSeedVal := LScript.Seed;
      if LSeedVal <= 0 then
      begin
        if (LG.ResObj.Find('settings') <> nil) and (LG.ResObj.Find('settings').JSONType = jtObject) then
          LSeedVal := Max(1, LG.ResObj.Objects['settings'].Get('seed', 2026))
        else
          LSeedVal := 2026;
      end;

      LNegBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LMotifs,
        LCorpus, LOpPins, LCompDirs, LG.TotalCells, Cardinal(LSeedVal));

      if LHasRelAnswerDir and (LNegBundle.Status <> nsSolved) then
      begin
        Result.Booleans['has_hard_contradiction'] := True;
        Result.Booleans['valid'] := False;
        LHardArr := Result.Arrays['hard_contradictions'];
        LContradObj := TJSONObject.Create;
        LContradObj.Add('cell_index', Max(0, LEval.ResolvedStartCell));
        LContradObj.Add('bar_index', Max(0, LEval.ResolvedStartCell div LG.StepsPerBar));
        LContradObj.Add('provider_key', 'layer2.production_graph');
        LContradObj.Add('pass_name', 'Phrase <-> Arrangement Bridge');
        LContradObj.Add('reason', LNegBundle.ConflictDetail);
        LContradObj.Add('suggested_relaxation', 'Unpin conflicting bar arc_drop, fix relation_id, or soften require to prefer');
        LConfRules := TJSONArray.Create;
        for J := 0 to High(LNegBundle.ConflictingRules) do
          LConfRules.Add(LNegBundle.ConflictingRules[J]);
        LConfOrigins := TJSONArray.Create(['operator', 'bridge_negotiator']);
        LContradObj.Add('conflicting_rules', LConfRules);
        LContradObj.Add('conflicting_origins', LConfOrigins);
        LHardArr.Add(LContradObj);
      end;

      for I := 0 to High(LScript.Directives) do
      begin
        if not (LScript.Directives[I].Kind in [wdkRelationAnswer, wdkRestBeforeAnswer]) then Continue;
        LRelPrevObj := TJSONObject.Create;
        LRelPrevObj.Add('kind', WfcDirectiveKindName(LScript.Directives[I].Kind));
        LRelPrevObj.Add('strength', WfcConstraintStrengthName(LScript.Directives[I].Strength));
        LRelPrevObj.Add('role', LScript.Directives[I].RoleOrProvider);
        LRelPrevObj.Add('phrase_index', LScript.Directives[I].PhraseIndex);
        LRelPrevObj.Add('relation_id', LScript.Directives[I].RelationId);
        LRelPrevObj.Add('conditional_on_answer', LScript.Directives[I].Kind = wdkRestBeforeAnswer);
        LRelPrevObj.Add('pre_answer_rest_steps', LScript.Directives[I].PreAnswerRestSteps);
        if (LScript.Directives[I].StartCell >= 0) then
        begin
          LRelPrevObj.Add('resolved_start_cell', LScript.Directives[I].StartCell);
          LRelPrevObj.Add('resolved_end_cell', LScript.Directives[I].EndCell);
        end;
        for J := 0 to High(LNegBundle.Decisions) do
          if ((LScript.Directives[I].PhraseIndex < 0) or
              (LNegBundle.Decisions[J].GlobalPhraseIndex = LScript.Directives[I].PhraseIndex)) and
             ((LScript.Directives[I].RelationId = '') or
              (LNegBundle.Decisions[J].RelationId = LScript.Directives[I].RelationId)) then
          begin
            case LNegBundle.Decisions[J].Status of
              nsSolved: LNegStatusStr := 'solved';
              nsProvenContradiction: LNegStatusStr := 'proven_contradiction';
              nsBudgetExhausted: LNegStatusStr := 'budget_exhausted';
              nsInvalidWiring: LNegStatusStr := 'invalid_wiring';
            else
              LNegStatusStr := 'unknown';
            end;
            LRelPrevObj.Add('negotiation_status', LNegStatusStr);
            LRelPrevObj.Add('reply_intent', ReplyIntentName(LNegBundle.Decisions[J].ReplyIntent));
            LRelPrevObj.Add('bridge_muted', LNegBundle.Decisions[J].BridgeMuted);
            LRelPrevObj.Add('donor_example_index', LNegBundle.Decisions[J].ExampleIndex);
            LRelPrevObj.Add('required_example_index', LNegBundle.Decisions[J].RequiredExampleIndex);
            LRelPrevObj.Add('opened_answer_bar', LNegBundle.Decisions[J].OpenedAnswerBar);
            LRelPrevObj.Add('opened_call_bar', LNegBundle.Decisions[J].OpenedCallBar);
            LRelPrevObj.Add('yielded_to_pin', LNegBundle.Decisions[J].YieldedToPin);
            LRelPrevObj.Add('chosen_arc', ProductionArcToken(LNegBundle.Decisions[J].ChosenArc));
            LRelPrevObj.Add('conflict', LNegBundle.Decisions[J].Status <> nsSolved);
            if LNegBundle.Decisions[J].ConflictDetail <> '' then
              LRelPrevObj.Add('conflict_detail', LNegBundle.Decisions[J].ConflictDetail);
            Break;
          end;
        if LHasRelAnswerDir and (LNegBundle.Status <> nsSolved) and (LRelPrevObj.Find('conflict') = nil) then
        begin
          LRelPrevObj.Add('conflict', True);
          LRelPrevObj.Add('conflict_detail', LNegBundle.ConflictDetail);
        end;
        LRelPrevArr.Add(LRelPrevObj);
      end;
    end;
    Result.Add('relationship_preview', LRelPrevArr);
    if (Result.Find('resolved_spans') <> nil) and (Result.Find('resolved_spans').JSONType = jtArray) then
      for I := 0 to Min(High(LEval.ResolvedSpans), Result.Arrays['resolved_spans'].Count - 1) do
      begin
        LStartF := LG.CellStartFrames[LEval.ResolvedSpans[I].StartCell];
        LEndF := LG.CellStartFrames[LEval.ResolvedSpans[I].EndCell] +
          LG.CellFrameCounts[LEval.ResolvedSpans[I].EndCell];
        Result.Arrays['resolved_spans'].Objects[I].Add('start_frame', LStartF);
        Result.Arrays['resolved_spans'].Objects[I].Add('end_frame', LEndF);
      end;
  except
    FreeAndNil(Result);
    FreeLoadedJobGraph(LG);
    raise;
  end;
  FreeLoadedJobGraph(LG);
end;

function BuildStudioWfcEditJobRequest(const ACatalogRoot, AJobId: String;
  const ARequestObj: TJSONObject; out AEvalJson: TJSONObject): TJSONObject;
var
  LJob, LRes, LNoteEdit, LMeta, LScriptObj, LReqSnap: TJSONObject;
  LParts: TJSONArray;
  LSections: TJSONArray;
  LScript: TWfcEditScript;
  LErr, LPlanHash, LLabel, LNewJobId, LProjId, LProjSha: String;
  LSeed, LProjRev, LStartBar, LEndBar, I: Integer;
  LAnyPart: Boolean;
begin
  Result := nil;
  AEvalJson := EvaluateStudioWfcEdit(ACatalogRoot, AJobId, ARequestObj);
  if AEvalJson.Get('has_hard_contradiction', False) or (not AEvalJson.Get('valid', False)) then
    Exit(nil);

  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  LReqSnap := nil;
  try
    try
      LReqSnap := ReadStudioJobRequest(ACatalogRoot, AJobId);
    except
      LReqSnap := nil;
    end;
    LRes := LJob.Objects['results'];
    LPlanHash := LRes.Get('plan_sha256', '');
    LProjId := LJob.Get('project_id', '');
    LProjRev := LJob.Get('project_revision', 1);
    LProjSha := LJob.Get('project_snapshot_sha256', '');
    if (LProjId = '') and (LReqSnap <> nil) then LProjId := LReqSnap.Get('project_id', '');
    if (LProjSha = '') and (LReqSnap <> nil) then LProjSha := LReqSnap.Get('project_snapshot_sha256', '');

    LSections := nil;
    if (LRes.Find('composition_sections') <> nil) and
       (LRes.Find('composition_sections').JSONType = jtArray) then
      LSections := LRes.Arrays['composition_sections']
    else if (LReqSnap <> nil) and (LReqSnap.Find('composition_sections') <> nil) and
            (LReqSnap.Find('composition_sections').JSONType = jtArray) then
      LSections := LReqSnap.Arrays['composition_sections'];

    if (AEvalJson.Find('resolved_directives') <> nil) and
       (AEvalJson.Find('resolved_directives').JSONType = jtArray) then
    begin
      LScriptObj := TJSONObject.Create([
        'wfc_directives', AEvalJson.Arrays['resolved_directives'].Clone,
        'seed', AEvalJson.Get('seed', 0),
        'origin', AEvalJson.Get('origin', 'operator')]);
      try
        Need(DecodeWfcEditScriptJSON(LScriptObj, LSections, LScript, LErr), LErr);
      finally
        LScriptObj.Free;
      end;
    end
    else
    begin
      Need(DecodeWfcEditScriptJSON(ARequestObj, LSections, LScript, LErr), LErr);
      ResolveRelationshipDirectiveSpans(LRes, LScript);
    end;
    LSeed := LScript.Seed;
    if LSeed <= 0 then
    begin
      if (LRes.Find('settings') <> nil) and (LRes.Find('settings').JSONType = jtObject) then
        LSeed := Max(1, LRes.Objects['settings'].Get('seed', 2026))
      else
        LSeed := 2026;
    end;
    LScript.Seed := LSeed;
    LScriptObj := EncodeWfcEditScriptJSON(LScript);
    try
      LParts := TJSONArray.Create;
      LAnyPart := False;
      for I := 0 to 5 do
      begin
        LParts.Add(AEvalJson.Arrays['armed_parts'].Booleans[I]);
        if AEvalJson.Arrays['armed_parts'].Booleans[I] then LAnyPart := True;
      end;
      { If only harmony or rhythm chords were constrained, arm bass/harmony/lead to re-align }
      if not LAnyPart then
      begin
        LParts.Booleans[0] := True;
        LParts.Booleans[1] := True;
        LParts.Booleans[2] := True;
      end;
      if AEvalJson.Get('edit_rhythm', False) and (not LParts.Booleans[0]) and (not LParts.Booleans[3]) then
        LParts.Booleans[0] := True;

      LNoteEdit := TJSONObject.Create;
      LNoteEdit.Add('start_frame', AEvalJson.Int64s['start_frame']);
      LNoteEdit.Add('end_frame', AEvalJson.Int64s['end_frame']);
      LNoteEdit.Add('parts', LParts);
      LNoteEdit.Add('harmony', AEvalJson.Get('edit_harmony', False));
      LNoteEdit.Add('rhythm', AEvalJson.Get('edit_rhythm', False));
      LNoteEdit.Add('seed', LSeed);
      { Store authoritative wfc_directives only; human-readable display text lives in wfc_script_display. }
      LNoteEdit.Add('wfc_script_display', LScriptObj.Strings['wfc_script_display']);
      LNoteEdit.Add('wfc_directives', LScriptObj.Arrays['wfc_directives'].Clone);
      if (AEvalJson.Find('resolved_spans') <> nil) and (AEvalJson.Find('resolved_spans').JSONType = jtArray) then
        LNoteEdit.Add('resolved_spans', AEvalJson.Arrays['resolved_spans'].Clone);

      LStartBar := Max(0, AEvalJson.Get('start_cell', 0) div 8);
      LEndBar := Max(LStartBar, AEvalJson.Get('end_cell', 0) div 8);
      LLabel := Trim(ARequestObj.Get('label', ''));
      if LLabel = '' then
        LLabel := Format('WFC Edit Bars %d-%d (%s)', [LStartBar + 1, LEndBar + 1, LScript.Origin]);
      LMeta := TJSONObject.Create([
        'label', Copy(LLabel, 1, 160),
        'start_bar', LStartBar,
        'end_bar', LEndBar,
        'mode', 'guided_inpaint']);

      LNewJobId := Trim(ARequestObj.Get('job_id', ''));
      if LNewJobId = '' then
        LNewJobId := 'wfcedit-' + IntToStr(Trunc((Now - 25569.0) * 86400000.0)) + '-' + IntToStr(Random(899999) + 100000);

      Result := TJSONObject.Create;
      Result.Add('format', 'pythian.studio.job.write.v1');
      Result.Add('job_id', LNewJobId);
      Result.Add('kind', 'instrumental_regenerate');
      Result.Add('project_id', LProjId);
      Result.Add('project_revision', LProjRev);
      Result.Add('project_snapshot_sha256', LProjSha);
      Result.Add('parent_job_id', AJobId);
      Result.Add('parent_plan_sha256', LPlanHash);
      Result.Add('note_edit', LNoteEdit);
      Result.Add('inpaint_meta', LMeta);
    finally
      LScriptObj.Free;
    end;
  finally
    LReqSnap.Free;
    LJob.Free;
  end;
end;

end.
