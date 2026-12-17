(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program PythianStyleExperiment;
{$mode delphi}
{$H+}

{ Isolated Studio experiment runner for controlled style-fidelity studies.
  Runs the authentic Studio project -> job -> worker -> saved-style pipeline
  strictly against a caller-selected isolated catalog root and read-only audio
  library, writing zero files outside the isolated catalog and configured
  PYTHIAN_STUDIO_* environment roots. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, StrUtils, Classes, Math, fpjson, jsonparser,
  pythian.audio,
  pythian.wave,
  pythian.hash,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker,
  pythian.tools.studio.styles,
  pythian.tools.studio.blend,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.inpaint;

function ArgValue(const AName: String; const ADefault: String = ''): String;
var
  I: Integer;
begin
  Result := ADefault;
  for I := 1 to ParamCount - 1 do
    if ParamStr(I) = AName then
      Exit(ParamStr(I + 1));
end;

function ArgInt64(const AName: String; const ADefault: Int64): Int64;
var
  S: String;
begin
  S := Trim(ArgValue(AName, ''));
  if S = '' then Exit(ADefault);
  Result := StrToInt64(S);
end;

function ArgInt(const AName: String; const ADefault: Integer): Integer;
var
  S: String;
begin
  S := Trim(ArgValue(AName, ''));
  if S = '' then Exit(ADefault);
  Result := StrToInt(S);
end;

function ArgBool(const AName: String; const ADefault: Boolean): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(ArgValue(AName, '')));
  if S = '' then Exit(ADefault);
  Result := (S = '1') or (S = 'true') or (S = 'yes') or (S = 'on');
end;

function ParseLevelsArray(const AText: String): TJSONArray;
var
  LParts: TStringList;
  I: Integer;
begin
  Result := TJSONArray.Create;
  LParts := TStringList.Create;
  try
    LParts.Delimiter := ',';
    LParts.StrictDelimiter := True;
    LParts.DelimitedText := AText;
    if LParts.Count <> 6 then
      raise EAudio.Create('--levels requires exactly 6 comma-separated integers');
    for I := 0 to 5 do
      Result.Add(StrToInt(Trim(LParts[I])));
  finally
    LParts.Free;
  end;
end;

function FindLibraryEntry(const ADiscovery: TJSONObject;
  const AMatch: String): TJSONObject;
var
  LEntries: TJSONArray;
  LEntry: TJSONObject;
  LNeedle, LTitle, LId: String;
  I: Integer;
begin
  Result := nil;
  LNeedle := LowerCase(Trim(AMatch));
  if LNeedle = '' then
    raise EAudio.Create('--match is required to locate a library recording');
  if not (ADiscovery.Find('entries') is TJSONArray) then
    raise EAudio.Create('Library discovery returned no entries array');
  LEntries := ADiscovery.Arrays['entries'];
  for I := 0 to LEntries.Count - 1 do
  begin
    if not (LEntries[I] is TJSONObject) then Continue;
    LEntry := LEntries.Objects[I];
    LTitle := LowerCase(LEntry.Get('collection_name', '') + ' / ' + LEntry.Get('original_name', ''));
    LId := LowerCase(LEntry.Get('entry_id', ''));
    if (LId = LNeedle) or (Pos(LNeedle, LTitle) > 0) then
      Exit(LEntry);
  end;
  raise EAudio.Create('No discovered library entry matched: ' + AMatch);
end;

function BuildMultiGraphObj(const AEvo: Integer; const APhysStrings: Boolean;
  const APhysDrums, APhysQuality: String;
  const AMatchPhraseBacking, AHarmonicGuard: Boolean;
  const ADisableDynamicVoices: Boolean = False;
  const AOrchMode: String = '';
  const APercKit: String = '';
  const AAuxPerc: String = '';
  const APinTempoBpm: Integer = 0;
  const ADisableRelationshipBridge: Boolean = False;
  const AExplicitBridgeDirections: Boolean = False;
  const AExpressionVersion: Integer = -1): TJSONObject;
var
  LDirs: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('evolution_steps', AEvo);
  Result.Add('physical_strings', APhysStrings);
  Result.Add('physical_drums', APhysDrums);
  Result.Add('physical_quality', APhysQuality);
  Result.Add('match_phrase_backing', AMatchPhraseBacking);
  Result.Add('harmonic_clash_guard', AHarmonicGuard);
  if ADisableDynamicVoices then
    Result.Add('disable_dynamic_voices', True);
  if (Trim(AOrchMode) <> '') and (LowerCase(Trim(AOrchMode)) <> 'auto') then
    Result.Add('orchestration_mode', LowerCase(Trim(AOrchMode)));
  if (Trim(APercKit) <> '') and (LowerCase(Trim(APercKit)) <> 'auto') then
    Result.Add('percussion_kit', LowerCase(Trim(APercKit)));
  if (Trim(AAuxPerc) <> '') and (LowerCase(Trim(AAuxPerc)) <> 'auto') then
    Result.Add('aux_percussion', LowerCase(Trim(AAuxPerc)));
  if APinTempoBpm >= 40 then
    Result.Add('pin_tempo_bpm', Min(240, APinTempoBpm));
  if (AExpressionVersion >= 0) and (AExpressionVersion <= 1) then
    Result.Add('expression_version', AExpressionVersion);
  if ADisableRelationshipBridge or AExplicitBridgeDirections then
  begin
    LDirs := TJSONObject.Create;
    LDirs.Add('version', 1);
    LDirs.Add('opening', False);
    LDirs.Add('disable_relationship_bridge', ADisableRelationshipBridge);
    Result.Add('directions', LDirs);
  end;
end;

procedure PrintJobSummary(const AJob: TJSONObject);
var
  LRes, LStyleCand, LSecObj, LPartObj: TJSONObject;
  LSecs, LParts: TJSONArray;
  LWavSha, LModelSha, LStyleSha, LPlanSha: String;
  I: Integer;
begin
  WriteLn('JOB_ID=', AJob.Get('job_id', ''));
  WriteLn('STATUS=', AJob.Get('status', ''));
  if AJob.Get('status', '') <> 'completed' then
  begin
    WriteLn('ERROR_CODE=', AJob.Get('error_code', ''));
    WriteLn('ERROR_MESSAGE=', AJob.Get('error_message', ''));
    Exit;
  end;
  LRes := nil;
  if AJob.Find('results') is TJSONObject then LRes := AJob.Objects['results'];
  LWavSha := '';
  LModelSha := '';
  LStyleSha := '';
  LPlanSha := '';
  if LRes <> nil then
  begin
    LModelSha := LRes.Get('model_sha256', '');
    LPlanSha := LRes.Get('plan_sha256', '');
    if LRes.Find('style_candidate') is TJSONObject then
    begin
      LStyleCand := LRes.Objects['style_candidate'];
      LStyleSha := LStyleCand.Get('sha256', '');
    end;
    if (LRes.Find('outputs') is TJSONArray) and (LRes.Arrays['outputs'].Count > 0) and
       (LRes.Arrays['outputs'][0] is TJSONObject) then
      LWavSha := LRes.Arrays['outputs'].Objects[0].Get('wav_sha256', '');
  end;
  WriteLn('MODEL_SHA256=', LModelSha);
  WriteLn('STYLE_CANDIDATE_SHA256=', LStyleSha);
  WriteLn('PLAN_SHA256=', LPlanSha);
  WriteLn('WAV_SHA256=', LWavSha);
  if (LRes <> nil) and (LRes.Find('parts') is TJSONArray) then
  begin
    LParts := LRes.Arrays['parts'];
    for I := 0 to LParts.Count - 1 do
      if LParts[I] is TJSONObject then
      begin
        LPartObj := LParts.Objects[I];
        WriteLn('PART_', I, '_SHA256=', LPartObj.Get('wav_sha256', ''));
      end;
  end;
  if (LRes <> nil) and (LRes.Find('composition_sections') is TJSONArray) then
  begin
    LSecs := LRes.Arrays['composition_sections'];
    WriteLn('COMPOSITION_SECTIONS_COUNT=', LSecs.Count);
    for I := 0 to LSecs.Count - 1 do
      if LSecs[I] is TJSONObject then
      begin
        LSecObj := LSecs.Objects[I];
        WriteLn(Format('SECTION_%d=%s|bars=%d..%d|frames=%d..%d|motif=%d|return=%s|cad=%s', [
          I,
          LSecObj.Get('section_id', ''),
          LSecObj.Get('start_bar', 0),
          LSecObj.Get('end_bar', 0),
          LSecObj.Get('start_frame', Int64(0)),
          LSecObj.Get('end_frame', Int64(0)),
          LSecObj.Get('motif_slot', -1),
          BoolToStr(LSecObj.Get('has_hook_return', False), 'true', 'false'),
          LSecObj.Get('cadence_summary', '')]));
      end;
  end;
end;

procedure CmdLearnWindow;
var
  LCatalog, LLibrary, LMatch, LJobId, LProjId, LName, LTag, LSaveStyle: String;
  LPhysDrums, LPhysQuality, LLevelsText: String;
  LStartFrame, LEndFrame: Int64;
  LDurationMs, LSeed, LTempo, LEvo, LRev: Integer;
  LPhysStrings, LMatchPhrase, LHarmGuard, LDisableBridge, LOk: Boolean;
  LPercKit, LAuxPerc, LOrchMode: String;
  LDisableDyn: Boolean;
  LPinTempoBpm, LExprVersion: Integer;
  LDisc, LEntry, LWrite, LPlaylist, LItem, LClip, LProject: TJSONObject;
  LJobReq, LInst, LMg, LEnq, LJob, LStyleWrite, LSavedStyle: TJSONObject;
  LItems, LClips, LCls, LClipCls: TJSONArray;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ExpandFileName(ArgValue('--library', ''));
  LMatch := ArgValue('--match', '');
  LJobId := ArgValue('--job-id', '');
  LProjId := ArgValue('--project-id', '');
  LName := ArgValue('--name', 'style-experiment');
  LTag := LowerCase(Trim(ArgValue('--tag', '')));
  LSaveStyle := Trim(ArgValue('--save-style', ''));
  LStartFrame := ArgInt64('--start-frame', 0);
  LEndFrame := ArgInt64('--end-frame', 0);
  LDurationMs := ArgInt('--duration-ms', 60000);
  LSeed := ArgInt('--seed', 2026);
  LTempo := ArgInt('--tempo', 116);
  LEvo := ArgInt('--evo', 0);
  LPhysStrings := ArgBool('--phys-strings', False);
  LPhysDrums := LowerCase(Trim(ArgValue('--phys-drums', 'off')));
  LPhysQuality := LowerCase(Trim(ArgValue('--phys-quality', 'studio')));
  LLevelsText := ArgValue('--levels', '86,82,74,86,80,56');
  LMatchPhrase := ArgBool('--match-phrase-backing', False);
  LHarmGuard := ArgBool('--harmonic-clash-guard', True);
  LDisableDyn := ArgBool('--disable-dynamic-voices', False);
  LOrchMode := LowerCase(Trim(ArgValue('--orchestration-mode', '')));
  LPercKit := LowerCase(Trim(ArgValue('--percussion-kit', '')));
  LAuxPerc := LowerCase(Trim(ArgValue('--aux-percussion', '')));
  LPinTempoBpm := ArgInt('--pin-tempo-bpm', 0);
  LExprVersion := ArgInt('--expression-version', -1);
  LDisableBridge := ArgBool('--disable-relationship-bridge', False);
  if LowerCase(Trim(ArgValue('--directions-bridge', ''))) = 'off' then
    LDisableBridge := True;

  if (LCatalog = '') or (LLibrary = '') or (LJobId = '') or (LProjId = '') then
    raise EAudio.Create('learn-window requires --catalog, --library, --match, --job-id, --project-id');

  ForceDirectories(LCatalog);
  LDisc := DiscoverStudioLibrary(LCatalog, LLibrary);
  LWrite := nil;
  LProject := nil;
  LJobReq := nil;
  LEnq := nil;
  LJob := nil;
  LStyleWrite := nil;
  LSavedStyle := nil;
  try
    LRev := LDisc.Integers['revision'];
    LEntry := FindLibraryEntry(LDisc, LMatch);
    if LEndFrame <= LStartFrame then
      LEndFrame := LEntry.Int64s['frame_count'];

    LClips := TJSONArray.Create;
    LClip := TJSONObject.Create;
    LClip.Add('start_frame', LStartFrame);
    LClip.Add('end_frame', LEndFrame);
    LClip.Add('included', True);
    LClipCls := TJSONArray.Create;
    if LTag <> '' then
      LClipCls.Add(LTag);
    LClip.Add('classifications', LClipCls);
    LClips.Add(LClip);

    LItem := TJSONObject.Create;
    LItem.Add('kind', 'library');
    LItem.Add('id', LEntry.Strings['entry_id']);
    LItem.Add('snapshot_sha256', LEntry.Strings['entry_snapshot_sha256']);
    LItem.Add('discovery_revision', LRev);
    LItem.Add('title', LEntry.Get('collection_name', '') + ' / ' + LEntry.Get('original_name', ''));
    LItem.Add('sample_rate', LEntry.Int64s['sample_rate']);
    LItem.Add('frame_count', LEntry.Int64s['frame_count']);
    LItem.Add('influence', 4);
    LItem.Add('extent', 'clips');
    if LTag <> '' then
    begin
      LCls := TJSONArray.Create;
      LCls.Add(LTag);
      LItem.Add('classifications', LCls);
    end;
    LItem.Add('clips', LClips);

    LItems := TJSONArray.Create;
    LItems.Add(LItem);
    LPlaylist := TJSONObject.Create;
    LPlaylist.Add('format', StudioPlaylistFormat);
    LPlaylist.Add('items', LItems);

    LWrite := TJSONObject.Create;
    LWrite.Add('format', StudioProjectWriteFormat);
    LWrite.Add('project_id', LProjId);
    LWrite.Add('expected_revision', 0);
    LWrite.Add('name', LName);
    LWrite.Add('style_intent', LTag);
    LWrite.Add('learning_mode', 'instrumental');
    LWrite.Add('sources', TJSONArray.Create);
    LWrite.Add('playlist', LPlaylist);

    LProject := SaveStudioProject(LCatalog, LWrite);
    WriteLn('PROJECT_ID=', LProject.Strings['project_id']);
    WriteLn('PROJECT_SNAPSHOT_SHA256=', LProject.Strings['snapshot_sha256']);

    LMg := BuildMultiGraphObj(LEvo, LPhysStrings, LPhysDrums, LPhysQuality,
      LMatchPhrase, LHarmGuard, LDisableDyn, LOrchMode, LPercKit, LAuxPerc,
      LPinTempoBpm, LDisableBridge,
      LowerCase(Trim(ArgValue('--directions-bridge', ''))) <> '', LExprVersion);
    LInst := TJSONObject.Create;
    LInst.Add('tempo_bpm', LTempo);
    LInst.Add('tonic', 0);
    LInst.Add('cells', 16);
    LInst.Add('instruments', TJSONArray.Create(['auto', 'auto', 'auto']));
    LInst.Add('levels', ParseLevelsArray(LLevelsText));
    LInst.Add('multi_graph', LMg);

    LJobReq := TJSONObject.Create;
    LJobReq.Add('format', StudioJobWriteFormat);
    LJobReq.Add('job_id', LJobId);
    LJobReq.Add('kind', 'instrumental_generate');
    LJobReq.Add('project_id', LProject.Strings['project_id']);
    LJobReq.Add('project_revision', LProject.Integers['revision']);
    LJobReq.Add('project_snapshot_sha256', LProject.Strings['snapshot_sha256']);
    LJobReq.Add('duration_ms', LDurationMs);
    LJobReq.Add('seeds', TJSONArray.Create([LSeed]));
    LJobReq.Add('instrumental', LInst);

    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete job ' + LJobId);

    if LSaveStyle <> '' then
    begin
      LStyleWrite := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', LJobId,
        'name', LSaveStyle]);
      LSavedStyle := SaveStudioStyle(LCatalog, LStyleWrite);
      WriteLn('SAVED_STYLE_ID=', LSavedStyle.Strings['id']);
      WriteLn('SAVED_STYLE_SHA256=', LSavedStyle.Strings['sha256']);
    end;
  finally
    LSavedStyle.Free;
    LStyleWrite.Free;
    LJob.Free;
    LEnq.Free;
    LJobReq.Free;
    LProject.Free;
    LWrite.Free;
    LDisc.Free;
  end;
end;

procedure CmdRunStyle;
var
  LCatalog, LLibrary, LStyleId, LProjId, LJobId: String;
  LPhysDrums, LPhysQuality, LOrchMode, LPercKit, LAuxPerc: String;
  LDurationMs, LSeed, LEvo, LPinTempoBpm, LExprVersion: Integer;
  LPhysStrings, LMatchPhrase, LHarmGuard, LDisableDyn, LDisableBridge, LOk: Boolean;
  LStyle, LProject, LJobReq, LMg, LEnq, LJob: TJSONObject;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ArgValue('--library', '');
  if LLibrary = '' then LLibrary := LCatalog + '-absent-library'
  else LLibrary := ExpandFileName(LLibrary);
  LStyleId := ArgValue('--style-id', '');
  LProjId := ArgValue('--project-id', '');
  LJobId := ArgValue('--job-id', '');
  LDurationMs := ArgInt('--duration-ms', 0);
  LSeed := ArgInt('--seed', 2026);
  LEvo := ArgInt('--evo', 0);
  LPhysStrings := ArgBool('--phys-strings', False);
  LPhysDrums := LowerCase(Trim(ArgValue('--phys-drums', 'off')));
  LPhysQuality := LowerCase(Trim(ArgValue('--phys-quality', 'studio')));
  LMatchPhrase := ArgBool('--match-phrase-backing', False);
  LHarmGuard := ArgBool('--harmonic-clash-guard', True);
  LDisableDyn := ArgBool('--disable-dynamic-voices', False);
  LOrchMode := LowerCase(Trim(ArgValue('--orchestration-mode', '')));
  LPercKit := LowerCase(Trim(ArgValue('--percussion-kit', '')));
  LAuxPerc := LowerCase(Trim(ArgValue('--aux-percussion', '')));
  LPinTempoBpm := ArgInt('--pin-tempo-bpm', 0);
  LExprVersion := ArgInt('--expression-version', -1);
  LDisableBridge := ArgBool('--disable-relationship-bridge', False);
  if LowerCase(Trim(ArgValue('--directions-bridge', ''))) = 'off' then
    LDisableBridge := True;

  if (LCatalog = '') or (LStyleId = '') or (LProjId = '') or (LJobId = '') then
    raise EAudio.Create('run-style requires --catalog, --style-id, --project-id, --job-id');

  LStyle := ReadStudioNamedStyle(LCatalog, LStyleId);
  LProject := nil;
  LJobReq := nil;
  LEnq := nil;
  LJob := nil;
  try
    if LDurationMs <= 0 then
    begin
      LDurationMs := LStyle.Get('preferred_duration_ms', 60000);
      if LDurationMs < 2000 then LDurationMs := 60000;
    end;
    LProject := ReadStudioProject(LCatalog, LProjId);
    LMg := BuildMultiGraphObj(LEvo, LPhysStrings, LPhysDrums, LPhysQuality,
      LMatchPhrase, LHarmGuard, LDisableDyn, LOrchMode, LPercKit, LAuxPerc,
      LPinTempoBpm, LDisableBridge,
      LowerCase(Trim(ArgValue('--directions-bridge', ''))) <> '', LExprVersion);

    LJobReq := TJSONObject.Create;
    LJobReq.Add('format', StudioJobWriteFormat);
    LJobReq.Add('job_id', LJobId);
    LJobReq.Add('kind', 'instrumental_style');
    LJobReq.Add('project_id', LProject.Strings['project_id']);
    LJobReq.Add('project_revision', LProject.Integers['revision']);
    LJobReq.Add('project_snapshot_sha256', LProject.Strings['snapshot_sha256']);
    LJobReq.Add('style_id', LStyleId);
    LJobReq.Add('duration_ms', LDurationMs);
    LJobReq.Add('seeds', TJSONArray.Create([LSeed]));
    LJobReq.Add('multi_graph', LMg);

    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete style job ' + LJobId);
  finally
    LJob.Free;
    LEnq.Free;
    LJobReq.Free;
    LProject.Free;
    LStyle.Free;
  end;
end;

function ParsePartFlagsArray(const AText: String): TJSONArray;
var
  LParts: TStringList;
  I: Integer;
  S: String;
begin
  Result := TJSONArray.Create;
  LParts := TStringList.Create;
  try
    LParts.Delimiter := ',';
    LParts.StrictDelimiter := True;
    LParts.DelimitedText := AText;
    if LParts.Count <> 6 then
      raise EAudio.Create('--parts requires exactly 6 comma-separated flags (0/1 or true/false)');
    for I := 0 to 5 do
    begin
      S := LowerCase(Trim(LParts[I]));
      Result.Add((S = '1') or (S = 'true') or (S = 'yes') or (S = 'on'));
    end;
  finally
    LParts.Free;
  end;
end;

procedure CmdRegenSection;
var
  LCatalog, LLibrary, LParentId, LJobId, LSecId, LSecKindWant, LPartsText, LLabel: String;
  LSecIdx, LSeed, LB0, LB1, I: Integer;
  LStartF, LEndF: Int64;
  LHarm, LRhy, LOk: Boolean;
  LHist, LSecObj, LEdit, LCtrl, LMeta, LJobReq, LEnq, LJob, LRow: TJSONObject;
  LSecs, LPartsArr, LCtrlParts: TJSONArray;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ArgValue('--library', '');
  if LLibrary = '' then LLibrary := LCatalog + '-absent-library'
  else LLibrary := ExpandFileName(LLibrary);
  LParentId := Trim(ArgValue('--parent-job', ''));
  LJobId := Trim(ArgValue('--job-id', ''));
  LSecId := Trim(ArgValue('--section-id', ''));
  LSecKindWant := LowerCase(Trim(ArgValue('--section-kind', '')));
  LSecIdx := ArgInt('--section-index', -1);
  LPartsText := ArgValue('--parts', '0,1,1,0,0,0');
  LHarm := ArgBool('--harmony', False);
  LRhy := ArgBool('--rhythm', False);
  LSeed := ArgInt('--seed', 3037);
  LLabel := Trim(ArgValue('--label', ''));

  if (LCatalog = '') or (LParentId = '') or (LJobId = '') then
    raise EAudio.Create('regen-section requires --catalog, --parent-job, --job-id');

  LHist := BuildStudioInpaintHistory(LCatalog, LParentId);
  LJobReq := nil;
  LEnq := nil;
  LJob := nil;
  try
    LSecObj := nil;
    if (LSecId <> '') or (LSecIdx >= 0) then
      LSecObj := FindStudioCompositionSection(LHist, LSecId, LSecIdx)
    else if (LSecKindWant <> '') and (LHist.Find('composition_sections') is TJSONArray) then
    begin
      LSecs := LHist.Arrays['composition_sections'];
      for I := 0 to LSecs.Count - 1 do
        if (LSecs[I] is TJSONObject) and
           (LowerCase(Trim(LSecs.Objects[I].Get('kind', ''))) = LSecKindWant) then
        begin
          LSecObj := LSecs.Objects[I];
          Break;
        end;
    end;
    if (LSecObj = nil) and (LHist.Find('composition_sections') is TJSONArray) and
       (LHist.Arrays['composition_sections'].Count > 1) then
      LSecObj := LHist.Arrays['composition_sections'].Objects[1];
    if LSecObj = nil then
      raise EAudio.Create('Target composition section not found in parent job ' + LParentId);

    LSecId := LSecObj.Get('section_id', '');
    LSecKindWant := LSecObj.Get('kind', '');
    LB0 := LSecObj.Get('start_bar', 0);
    LB1 := LSecObj.Get('end_bar', LB0);
    LStartF := LSecObj.Get('start_frame', Int64(0));
    LEndF := LSecObj.Get('end_frame', Int64(0));
    if LLabel = '' then LLabel := 'Section regen ' + LSecId;

    WriteLn('TARGET_SECTION_ID=', LSecId);
    WriteLn('TARGET_SECTION_KIND=', LSecKindWant);
    WriteLn('TARGET_BARS=', LB0, '..', LB1);
    WriteLn('TARGET_FRAMES=', LStartF, '..', LEndF);

    LCtrlParts := TJSONArray.Create;
    for I := 0 to 2 do
    begin
      LRow := TJSONObject.Create;
      LRow.Add('minimum_pitch', 0);
      LRow.Add('maximum_pitch', 127);
      LRow.Add('activity_bias', 0);
      LRow.Add('velocity_percent', 100);
      LRow.Add('gate_percent', 100);
      LCtrlParts.Add(LRow);
    end;
    LCtrl := TJSONObject.Create;
    LCtrl.Add('guide', False);
    LCtrl.Add('tonic_bias', 0);
    LCtrl.Add('parts', LCtrlParts);

    LPartsArr := ParsePartFlagsArray(LPartsText);
    LEdit := TJSONObject.Create;
    LEdit.Add('start_frame', LStartF);
    LEdit.Add('end_frame', LEndF);
    LEdit.Add('parts', LPartsArr);
    LEdit.Add('harmony', LHarm);
    LEdit.Add('rhythm', LRhy);
    LEdit.Add('tonic', Max(0, Min(11, LHist.Get('tonic', 0))));
    LEdit.Add('seed', Int64(LSeed));
    LEdit.Add('controls', LCtrl);

    LMeta := TJSONObject.Create;
    LMeta.Add('label', LLabel);
    LMeta.Add('start_bar', LB0);
    LMeta.Add('end_bar', LB1);
    LMeta.Add('mode', 'guided_inpaint');
    if LSecId <> '' then LMeta.Add('section_id', LSecId);
    if LSecKindWant <> '' then LMeta.Add('section_kind', LSecKindWant);

    LJobReq := TJSONObject.Create;
    LJobReq.Add('format', StudioJobWriteFormat);
    LJobReq.Add('job_id', LJobId);
    LJobReq.Add('kind', 'instrumental_regenerate');
    LJobReq.Add('project_id', LHist.Get('project_id', ''));
    LJobReq.Add('project_revision', LHist.Get('project_revision', 1));
    LJobReq.Add('project_snapshot_sha256', LHist.Get('project_snapshot_sha256', ''));
    LJobReq.Add('parent_job_id', LParentId);
    LJobReq.Add('parent_plan_sha256', LHist.Get('plan_sha256', ''));
    LJobReq.Add('note_edit', LEdit);
    LJobReq.Add('inpaint_meta', LMeta);
    LJobReq.Add('variant_label', LLabel);

    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete regen-section job ' + LJobId);
  finally
    LJob.Free;
    LEnq.Free;
    LJobReq.Free;
    LHist.Free;
  end;
end;

procedure CmdBlendStyles;
var
  LCatalog, LLibrary, LLeftId, LRightId, LProjId, LJobId, LSaveName: String;
  LPhysDrums, LPhysQuality, LTempoMode, LOrchMode, LPercKit, LAuxPerc: String;
  LDurationMs, LSeed, LEvo, LPinTempoBpm, LExprVersion: Integer;
  LHarmId, LHarmEnr, LRhyId, LRhyEnr, LMelId, LMelEnr: Integer;
  LFormId, LFormEnr, LSoundId, LSoundEnr, LInstId, LInstEnr, LExprId, LExprEnr: Integer;
  LPhysStrings, LMatchPhrase, LHarmGuard, LDisableDyn, LDisableBridge, LOk: Boolean;
  LProject, LJobReq, LMg, LBlend, LDims, LEnq, LJob, LSaveWrite, LSavedStyle: TJSONObject;
  function DimObj(const AId, AEnr: Integer; const ALock: Boolean = False; const AParent: Integer = -1): TJSONObject;
  begin
    Result := TJSONObject.Create([
      'identity_percent', AId,
      'enrichment_percent', AEnr,
      'lock_mode', IfThen(ALock, 'explicit_lock', 'learned_preference'),
      'locked_parent', AParent]);
  end;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ArgValue('--library', '');
  if LLibrary = '' then LLibrary := LCatalog + '-absent-library'
  else LLibrary := ExpandFileName(LLibrary);
  LLeftId := ArgValue('--left-style', '');
  LRightId := ArgValue('--right-style', '');
  LProjId := ArgValue('--project-id', '');
  LJobId := ArgValue('--job-id', '');
  LSaveName := ArgValue('--save-style', '');
  LDurationMs := ArgInt('--duration-ms', 65000);
  LSeed := ArgInt('--seed', 2026);
  LEvo := ArgInt('--evo', 0);
  LTempoMode := ArgValue('--tempo-mode', 'weighted');
  LPhysStrings := ArgBool('--phys-strings', True);
  LPhysDrums := LowerCase(Trim(ArgValue('--phys-drums', 'on')));
  LPhysQuality := LowerCase(Trim(ArgValue('--phys-quality', 'studio')));
  LMatchPhrase := ArgBool('--match-phrase-backing', False);
  LHarmGuard := ArgBool('--harmonic-clash-guard', True);
  LDisableDyn := ArgBool('--disable-dynamic-voices', False);
  LOrchMode := LowerCase(Trim(ArgValue('--orchestration-mode', '')));
  LPercKit := LowerCase(Trim(ArgValue('--percussion-kit', '')));
  LAuxPerc := LowerCase(Trim(ArgValue('--aux-percussion', '')));
  LPinTempoBpm := ArgInt('--pin-tempo-bpm', 0);
  LExprVersion := ArgInt('--expression-version', -1);
  LDisableBridge := ArgBool('--disable-relationship-bridge', False);

  LHarmId := ArgInt('--harm-id', 50); LHarmEnr := ArgInt('--harm-enr', 50);
  LRhyId := ArgInt('--rhy-id', 0); LRhyEnr := ArgInt('--rhy-enr', 100);
  LMelId := ArgInt('--mel-id', 75); LMelEnr := ArgInt('--mel-enr', 50);
  LFormId := ArgInt('--form-id', 0); LFormEnr := ArgInt('--form-enr', 50);
  LSoundId := ArgInt('--sound-id', 0); LSoundEnr := ArgInt('--sound-enr', 0);
  LInstId := ArgInt('--inst-id', 0); LInstEnr := ArgInt('--inst-enr', 0);
  LExprId := ArgInt('--expr-id', 0); LExprEnr := ArgInt('--expr-enr', 50);

  if (LCatalog = '') or (LLeftId = '') or (LRightId = '') or (LProjId = '') or (LJobId = '') then
    raise EAudio.Create('blend-styles requires --catalog, --left-style, --right-style, --project-id, --job-id');

  LProject := ReadStudioProject(LCatalog, LProjId);
  LJobReq := nil; LEnq := nil; LJob := nil; LSavedStyle := nil;
  try
    LMg := BuildMultiGraphObj(LEvo, LPhysStrings, LPhysDrums, LPhysQuality,
      LMatchPhrase, LHarmGuard, LDisableDyn, LOrchMode, LPercKit, LAuxPerc,
      LPinTempoBpm, LDisableBridge,
      LowerCase(Trim(ArgValue('--directions-bridge', ''))) <> '', LExprVersion);
    LDims := TJSONObject.Create([
      'harmony', DimObj(LHarmId, LHarmEnr),
      'rhythm', DimObj(LRhyId, LRhyEnr),
      'melody', DimObj(LMelId, LMelEnr),
      'form', DimObj(LFormId, LFormEnr),
      'sound', DimObj(LSoundId, LSoundEnr, LSoundEnr = 0, IfThen(LSoundId > 50, 1, 0)),
      'instruments', DimObj(LInstId, LInstEnr, LInstEnr = 0, IfThen(LInstId > 50, 1, 0)),
      'expression', DimObj(LExprId, LExprEnr)]);
    LBlend := TJSONObject.Create([
      'format', StudioBlendFormat,
      'right_style_id', LRightId,
      'tempo_mode', LTempoMode,
      'context', 0,
      'dimensions', LDims]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', LJobId,
      'kind', 'instrumental_style',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'style_id', LLeftId,
      'duration_ms', Int64(LDurationMs),
      'seeds', TJSONArray.Create([LSeed]),
      'style_blend', LBlend,
      'multi_graph', LMg]);

    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete blend job ' + LJobId);
    if LSaveName <> '' then
    begin
      LSaveWrite := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', LJobId,
        'name', LSaveName]);
      try
        LSavedStyle := SaveStudioStyle(LCatalog, LSaveWrite);
        WriteLn('SAVED_STYLE_ID=', LSavedStyle.Get('id', ''));
        WriteLn('SAVED_STYLE_SHA256=', LSavedStyle.Get('sha256', ''));
      finally
        LSaveWrite.Free;
      end;
    end;
  finally
    LSavedStyle.Free;
    LJob.Free;
    LEnq.Free;
    LJobReq.Free;
    LProject.Free;
  end;
end;

procedure CmdWfcEdit;
var
  LCatalog, LLibrary, LParentId, LJobId, LScript, LLabel: String;
  LSeed: Integer;
  LEvalOnly, LOk: Boolean;
  LReq, LEval, LJobReq, LEnq, LJob: TJSONObject;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ArgValue('--library', '');
  if LLibrary = '' then LLibrary := LCatalog + '-absent-library'
  else LLibrary := ExpandFileName(LLibrary);
  LParentId := ArgValue('--parent-job', '');
  LJobId := ArgValue('--job-id', '');
  LScript := ArgValue('--script', '');
  LSeed := ArgInt('--seed', 2027);
  LLabel := ArgValue('--label', '');
  LEvalOnly := ArgBool('--evaluate-only', False);

  if (LCatalog = '') or (LParentId = '') or (LScript = '') then
    raise EAudio.Create('wfc-edit requires --catalog, --parent-job, --script');

  LReq := TJSONObject.Create([
    'parent_job_id', LParentId,
    'wfc_script', LScript,
    'seed', LSeed,
    'origin', 'pascal']);
  if LJobId <> '' then LReq.Add('job_id', LJobId);
  if LLabel <> '' then LReq.Add('label', LLabel);
  LEval := nil; LJobReq := nil; LEnq := nil; LJob := nil;
  try
    if LEvalOnly then
    begin
      LEval := EvaluateStudioWfcEdit(LCatalog, LParentId, LReq);
      WriteLn(LEval.FormatJSON([], 2));
      Exit;
    end;
    LJobReq := BuildStudioWfcEditJobRequest(LCatalog, LParentId, LReq, LEval);
    if LJobReq = nil then
    begin
      WriteLn('WFC_EDIT_BLOCKED=true');
      if LEval <> nil then WriteLn(LEval.FormatJSON([], 2));
      Halt(3);
    end;
    if LJobId = '' then LJobId := LJobReq.Strings['job_id'];
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete wfc-edit job ' + LJobId);
  finally
    LJob.Free;
    LEnq.Free;
    LJobReq.Free;
    LEval.Free;
    LReq.Free;
  end;
end;

procedure CmdReperform;
var
  LCatalog, LLibrary, LParentId, LJobId, LToneJson, LToneFile, LLabel: String;
  LRigRole, LExprVersion: Integer;
  LOk, LBypassFx: Boolean;
  LParent, LParentReq, LParentRes, LReq, LEnq, LJob, LSD, LMixObj: TJSONObject;
  LToneRigs, LMixParts: TJSONArray;
  LParsed: TJSONData;
  LSL: TStringList;
  I: Integer;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LLibrary := ArgValue('--library', '');
  if LLibrary = '' then LLibrary := LCatalog + '-absent-library'
  else LLibrary := ExpandFileName(LLibrary);
  LParentId := ArgValue('--parent-job', '');
  LJobId := ArgValue('--job-id', '');
  LRigRole := ArgInt('--tone-rig-role', -1);
  LExprVersion := ArgInt('--expression-version', -1);
  LToneJson := ArgValue('--tone-rig-json', '');
  LToneFile := ArgValue('--tone-rig-file', '');
  LBypassFx := ArgBool('--bypass-effects', False);
  if (Trim(LToneJson) = '') and (Trim(LToneFile) <> '') then
  begin
    LSL := TStringList.Create;
    try
      LSL.LoadFromFile(LToneFile);
      LToneJson := LSL.Text;
    finally
      LSL.Free;
    end;
  end;
  LLabel := ArgValue('--variant-label', 'Reperform Variant');

  if (LCatalog = '') or (LParentId = '') or (LJobId = '') then
    raise EAudio.Create('reperform requires --catalog, --parent-job, --job-id');

  LParent := nil; LReq := nil; LEnq := nil; LJob := nil;
  try
    LParent := ReadStudioJob(LCatalog, LParentId);
    LParentReq := LParent.Objects['request'];
    LParentRes := LParent.Objects['results'];
    LReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', LJobId,
      'kind', 'instrumental_reperform',
      'project_id', LParentReq.Strings['project_id'],
      'project_revision', LParentReq.Integers['project_revision'],
      'project_snapshot_sha256', LParentReq.Strings['project_snapshot_sha256'],
      'parent_job_id', LParentId,
      'parent_plan_sha256', LParentRes.Strings['plan_sha256'],
      'variant_label', LLabel]);
    if (LExprVersion >= 0) and (LExprVersion <= 1) then
      LReq.Add('expression_version', LExprVersion);
    if (LRigRole >= 0) and (LRigRole <= 2) and (Trim(LToneJson) <> '') then
    begin
      LParsed := GetJSON(LToneJson);
      if not (LParsed is TJSONObject) then
      begin
        LParsed.Free;
        raise EAudio.Create('--tone-rig-json must be a JSON object');
      end;
      LToneRigs := TJSONArray.Create;
      for I := 0 to 2 do
        if I = LRigRole then LToneRigs.Add(LParsed)
        else LToneRigs.Add(TJSONNull.Create);
      LReq.Add('tone_rigs', LToneRigs);
    end;
    if LBypassFx then
    begin
      if (LParentRes.Find('settings') <> nil) and
         (LParentRes.Objects['settings'].Find('sound_design') <> nil) and
         (LParentRes.Objects['settings'].Find('sound_design').JSONType = jtObject) then
      begin
        LSD := TJSONObject(LParentRes.Objects['settings'].Objects['sound_design'].Clone);
        if (LSD.Find('mix') <> nil) and (LSD.Find('mix').JSONType = jtObject) then
        begin
          LMixObj := LSD.Objects['mix'];
          LMixObj.Booleans['bypass'] := True;
          if (LMixObj.Find('parts') <> nil) and (LMixObj.Find('parts').JSONType = jtArray) then
          begin
            LMixParts := LMixObj.Arrays['parts'];
            for I := 0 to LMixParts.Count - 1 do
              if LMixParts[I].JSONType = jtObject then
                LMixParts.Objects[I].Booleans['bypass'] := True;
          end;
        end;
        LReq.Add('sound_design', LSD);
      end
      else
        raise EAudio.Create('Parent job has no settings.sound_design to clone for --bypass-effects');
    end;
    LEnq := EnqueueStudioJob(LCatalog, LReq);
    LOk := RunStudioWorker(LCatalog, LJobId, LLibrary);
    LJob := ReadStudioJob(LCatalog, LJobId);
    PrintJobSummary(LJob);
    if not LOk or (LJob.Get('status', '') <> 'completed') then
      raise EAudio.Create('Worker did not complete reperform job ' + LJobId);
  finally
    LJob.Free;
    LEnq.Free;
    LReq.Free;
    LParent.Free;
  end;
end;

procedure MeasureSamplesStats(const ASamples: TAudioSamples; const AChannels,
  AStartFrame, AEndFrame: Integer; out ARmsDb, APeakDb: Double);
var
  LS0, LS1, I, LCh: Integer;
  LSumSq, LPeak, LV, LRms: Double;
  LCount: Int64;
begin
  LCh := Max(1, AChannels);
  LS0 := Max(0, AStartFrame) * LCh;
  LS1 := Min(Length(ASamples), Max(AStartFrame, AEndFrame) * LCh);
  LSumSq := 0.0;
  LPeak := 0.0;
  LCount := 0;
  for I := LS0 to LS1 - 1 do
  begin
    LV := Abs(ASamples[I]);
    if LV > LPeak then LPeak := LV;
    LSumSq := LSumSq + LV * LV;
    Inc(LCount);
  end;
  if LCount > 0 then LRms := Sqrt(LSumSq / (1.0 * LCount)) else LRms := 0.0;
  if LRms > 1E-9 then ARmsDb := 20.0 * Log10(LRms) else ARmsDb := -180.0;
  if LPeak > 1E-9 then APeakDb := 20.0 * Log10(LPeak) else APeakDb := -180.0;
end;

procedure CmdLevelMatch;
var
  LInPath, LOutPath, LTargetStr, LCeilStr: String;
  LTargetDb, LCeilDb, LInRms, LInPeak, LOutRms, LOutPeak, LGainDb, LGainLin, LMaxGainDb: Double;
  LClip, LOutClip: TAudioClip;
  LSamples: TAudioSamples;
  LBytes: TAudioBytes;
  I: Integer;
  LFS: TFormatSettings;
begin
  LInPath := ExpandFileName(ArgValue('--in', ''));
  LOutPath := ExpandFileName(ArgValue('--out', ''));
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  LTargetStr := ArgValue('--target-rms-db', '-16.0');
  LCeilStr := ArgValue('--max-peak-db', '-1.0');
  LTargetDb := StrToFloatDef(LTargetStr, -16.0, LFS);
  LCeilDb := StrToFloatDef(LCeilStr, -1.0, LFS);
  if (LInPath = '') or (LOutPath = '') then
    raise EAudio.Create('level-match requires --in and --out');

  LClip := LoadWave(LInPath);
  LOutClip := nil;
  try
    LSamples := LClip.CopySamples;
    MeasureSamplesStats(LSamples, LClip.Channels, 0, LClip.FrameCount, LInRms, LInPeak);
    if LInRms <= -120.0 then
      LGainDb := 0.0
    else
    begin
      LGainDb := LTargetDb - LInRms;
      LMaxGainDb := LCeilDb - LInPeak;
      if LGainDb > LMaxGainDb then LGainDb := LMaxGainDb;
    end;
    LGainLin := Power(10.0, LGainDb / 20.0);
    for I := 0 to High(LSamples) do
      LSamples[I] := EnsureRange(LSamples[I] * LGainLin, -0.999, 0.999);
    MeasureSamplesStats(LSamples, LClip.Channels, 0, LClip.FrameCount, LOutRms, LOutPeak);
    LOutClip := TAudioClip.Create(LClip.SampleRate, LClip.Channels, LSamples);
    LBytes := EncodeWavePcm16(LOutClip);
    ForceDirectories(ExtractFileDir(LOutPath));
    SaveWavePcm16(LOutPath, LOutClip);
    WriteLn(Format('IN_RMS_DB=%.2f IN_PEAK_DB=%.2f GAIN_DB=%.2f OUT_RMS_DB=%.2f OUT_PEAK_DB=%.2f OUT_SHA256=%s', [
      LInRms, LInPeak, LGainDb, LOutRms, LOutPeak, Sha256Bytes(LBytes)], LFS));
  finally
    LOutClip.Free;
    LClip.Free;
  end;
end;

procedure CmdLevelMatchGroup;
type
  TGroupItem = record
    InPath: String;
    OutPath: String;
    InRmsDb: Double;
    InPeakDb: Double;
    GainDb: Double;
    OutRmsDb: Double;
    OutPeakDb: Double;
    OutSha256: String;
    Silent: Boolean;
  end;
var
  LInputs: TStringList;
  LItems: array of TGroupItem;
  LOutDir, LReceiptPath, LListStr, S, LDiskSha: String;
  LDiskStream: TFileStream;
  LTargetDb, LCeilDb, LCommonTargetDb, LAttainable, LGainLin: Double;
  LMinOutRms, LMaxOutRms, LSpreadDb: Double;
  LClip, LOutClip: TAudioClip;
  LSamples: TAudioSamples;
  LBytes: TAudioBytes;
  LReceipt, LEntry: TJSONObject;
  LFilesArr: TJSONArray;
  LFS: TFormatSettings;
  LOutSL: TStringList;
  I, J, K, LActiveCount: Integer;
begin
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  LTargetDb := StrToFloatDef(ArgValue('--target-rms-db', '-16.0'), -16.0, LFS);
  LCeilDb := StrToFloatDef(ArgValue('--max-peak-db', '-1.0'), -1.0, LFS);
  LOutDir := Trim(ArgValue('--out-dir', ''));
  LReceiptPath := Trim(ArgValue('--receipt', ''));
  if LOutDir = '' then
    raise EAudio.Create('level-match-group requires --out-dir');
  LOutDir := ExpandFileName(LOutDir);

  LInputs := TStringList.Create;
  try
    for I := 1 to ParamCount - 1 do
      if ParamStr(I) = '--in' then
      begin
        S := Trim(ParamStr(I + 1));
        if S <> '' then LInputs.Add(ExpandFileName(S));
      end;
    LListStr := Trim(ArgValue('--inputs', ''));
    if LListStr <> '' then
    begin
      LOutSL := TStringList.Create;
      try
        LOutSL.Delimiter := ';';
        LOutSL.StrictDelimiter := True;
        LOutSL.DelimitedText := LListStr;
        for I := 0 to LOutSL.Count - 1 do
        begin
          S := Trim(LOutSL[I]);
          if S <> '' then LInputs.Add(ExpandFileName(S));
        end;
      finally
        LOutSL.Free;
      end;
    end;
    if LInputs.Count < 2 then
      raise EAudio.Create('level-match-group requires at least 2 input WAVs via --in or --inputs');

    if LReceiptPath <> '' then
      LReceiptPath := ExpandFileName(LReceiptPath);

    { Preflight path collision checks BEFORE touching disk:
      reject duplicate canonical inputs, duplicate output basenames,
      input==output overwrite, or receipt colliding with any input/output WAV. }
    SetLength(LItems, LInputs.Count);
    for I := 0 to LInputs.Count - 1 do
    begin
      LItems[I].InPath := ExpandFileName(LInputs[I]);
      LItems[I].OutPath := ExpandFileName(IncludeTrailingPathDelimiter(LOutDir) + ExtractFileName(LItems[I].InPath));
      if not FileExists(LItems[I].InPath) then
        raise EAudio.Create('level-match-group input file not found: ' + LItems[I].InPath);
      if SameText(LItems[I].InPath, LItems[I].OutPath) then
        raise EAudio.Create('level-match-group refuses to overwrite input file in place: ' + LItems[I].OutPath);
      if (LReceiptPath <> '') and (SameText(LReceiptPath, LItems[I].InPath) or SameText(LReceiptPath, LItems[I].OutPath)) then
        raise EAudio.Create('level-match-group receipt path collides with audio file: ' + LReceiptPath);
      for J := 0 to I - 1 do
      begin
        if SameText(LItems[I].InPath, LItems[J].InPath) then
          raise EAudio.Create('level-match-group duplicate input path: ' + LItems[I].InPath);
        if SameText(LItems[I].OutPath, LItems[J].OutPath) then
          raise EAudio.CreateFmt(
            'level-match-group output basename collision ("%s") between "%s" and "%s"; rename inputs to unique filenames before matching',
            [ExtractFileName(LItems[I].OutPath), LItems[J].InPath, LItems[I].InPath]);
      end;
    end;

    LCommonTargetDb := LTargetDb;
    LActiveCount := 0;
    { Pass 1: Measure every WAV and find the highest peak-safe common target RMS across the whole group. }
    for I := 0 to LInputs.Count - 1 do
    begin
      LClip := LoadWave(LItems[I].InPath);
      try
        LSamples := LClip.CopySamples;
        MeasureSamplesStats(LSamples, LClip.Channels, 0, LClip.FrameCount,
          LItems[I].InRmsDb, LItems[I].InPeakDb);
        LItems[I].Silent := (LItems[I].InRmsDb <= -120.0);
        if not LItems[I].Silent then
        begin
          Inc(LActiveCount);
          LAttainable := LItems[I].InRmsDb + (LCeilDb - LItems[I].InPeakDb);
          if LAttainable < LCommonTargetDb then
            LCommonTargetDb := LAttainable;
        end;
      finally
        LClip.Free;
      end;
    end;

    ForceDirectories(LOutDir);
    LMinOutRms := 1e9;
    LMaxOutRms := -1e9;
    { Pass 2: Render every WAV to the exact common group RMS target with zero peak clipping. }
    for I := 0 to High(LItems) do
    begin
      LClip := LoadWave(LItems[I].InPath);
      LOutClip := nil;
      try
        LSamples := LClip.CopySamples;
        if LItems[I].Silent then
          LItems[I].GainDb := 0.0
        else
          LItems[I].GainDb := LCommonTargetDb - LItems[I].InRmsDb;
        LGainLin := Power(10.0, LItems[I].GainDb / 20.0);
        for K := 0 to High(LSamples) do
          LSamples[K] := EnsureRange(LSamples[K] * LGainLin, -0.999, 0.999);
        MeasureSamplesStats(LSamples, LClip.Channels, 0, LClip.FrameCount,
          LItems[I].OutRmsDb, LItems[I].OutPeakDb);
        LOutClip := TAudioClip.Create(LClip.SampleRate, LClip.Channels, LSamples);
        LBytes := EncodeWavePcm16(LOutClip);
        LItems[I].OutSha256 := Sha256Bytes(LBytes);
        SaveWavePcm16(LItems[I].OutPath, LOutClip);
        if not LItems[I].Silent then
        begin
          if LItems[I].OutRmsDb < LMinOutRms then LMinOutRms := LItems[I].OutRmsDb;
          if LItems[I].OutRmsDb > LMaxOutRms then LMaxOutRms := LItems[I].OutRmsDb;
        end;
      finally
        LOutClip.Free;
        LClip.Free;
      end;
    end;

    if LActiveCount >= 2 then
      LSpreadDb := LMaxOutRms - LMinOutRms
    else
      LSpreadDb := 0.0;
    if LSpreadDb > 0.20 then
      raise EAudio.CreateFmt('level-match-group exceeded 0.20 dB tolerance (spread=%.3f dB)', [LSpreadDb]);

    { Post-write verification: re-read every output WAV from disk and confirm its SHA-256
      matches the recorded digest before finalizing the receipt. }
    for J := 0 to High(LItems) do
    begin
      LDiskStream := TFileStream.Create(LItems[J].OutPath, fmOpenRead or fmShareDenyNone);
      try
        LDiskSha := LowerCase(Sha256Stream(LDiskStream, LDiskStream.Size));
      finally
        LDiskStream.Free;
      end;
      if not SameText(LDiskSha, LItems[J].OutSha256) then
        raise EAudio.CreateFmt('level-match-group post-write SHA-256 mismatch on "%s" (disk=%s expected=%s)',
          [LItems[J].OutPath, LDiskSha, LItems[J].OutSha256]);
    end;

    LReceipt := TJSONObject.Create;
    try
      LReceipt.Add('format', 'pythian.audition.loudness_receipt.v1');
      LReceipt.Add('requested_target_rms_db', LTargetDb);
      LReceipt.Add('max_peak_db', LCeilDb);
      LReceipt.Add('common_target_rms_db', LCommonTargetDb);
      LReceipt.Add('max_spread_db', LSpreadDb);
      LReceipt.Add('within_tolerance', LSpreadDb <= 0.20);
      LReceipt.Add('tolerance_db', 0.20);
      LReceipt.Add('operator_listening_status', 'pending');
      LFilesArr := TJSONArray.Create;
      LReceipt.Add('files', LFilesArr);
      for J := 0 to High(LItems) do
      begin
        LEntry := TJSONObject.Create;
        LEntry.Add('file', ExtractFileName(LItems[J].OutPath));
        LEntry.Add('in_rms_db', LItems[J].InRmsDb);
        LEntry.Add('in_peak_db', LItems[J].InPeakDb);
        LEntry.Add('gain_db', LItems[J].GainDb);
        LEntry.Add('out_rms_db', LItems[J].OutRmsDb);
        LEntry.Add('out_peak_db', LItems[J].OutPeakDb);
        LEntry.Add('out_sha256', LItems[J].OutSha256);
        LFilesArr.Add(LEntry);
      end;
      if LReceiptPath <> '' then
      begin
        LReceiptPath := ExpandFileName(LReceiptPath);
        ForceDirectories(ExtractFileDir(LReceiptPath));
        LOutSL := TStringList.Create;
        try
          LOutSL.Text := LReceipt.FormatJSON();
          LOutSL.SaveToFile(LReceiptPath);
        finally
          LOutSL.Free;
        end;
      end;
      WriteLn(Format('GROUP_COUNT=%d COMMON_TARGET_RMS_DB=%.2f MAX_SPREAD_DB=%.3f RECEIPT=%s', [
        Length(LItems), LCommonTargetDb, LSpreadDb, LReceiptPath], LFS));
    finally
      LReceipt.Free;
    end;
  finally
    LInputs.Free;
  end;
end;

procedure CmdTruncateControl;
var
  LInPath, LOutPath, LCatalog, LJobId: String;
  LClip, LTrunc: TAudioClip;
  LSrcSamples, LTruncSamples: TAudioSamples;
  LJob, LRes: TJSONObject;
  LSecs: TJSONArray;
  LTotalFrames, LCutFrame, LLast1sStart, LCh, I, LFadeFrames: Integer;
  LPlanFinalRms, LPlanPeak, LTruncFinalRms, LTruncPeak, LFade: Double;
  LFS: TFormatSettings;
begin
  LInPath := ExpandFileName(ArgValue('--in', ''));
  LOutPath := ExpandFileName(ArgValue('--out', ''));
  LCatalog := ArgValue('--catalog', '');
  LJobId := ArgValue('--job-id', '');
  LCutFrame := ArgInt('--cut-frame', 0);
  if (LInPath = '') or (LOutPath = '') then
    raise EAudio.Create('truncate-control requires --in and --out');

  LClip := LoadWave(LInPath);
  LTrunc := nil;
  try
    LCh := Max(1, LClip.Channels);
    LTotalFrames := LClip.FrameCount;
    LSrcSamples := LClip.CopySamples;
    if (LCutFrame <= 0) and (LCatalog <> '') and (LJobId <> '') then
    begin
      LJob := ReadStudioJob(ExpandFileName(LCatalog), LJobId);
      try
        if (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
        begin
          LRes := LJob.Objects['results'];
          if (LRes.Find('composition_sections') <> nil) and
             (LRes.Find('composition_sections').JSONType = jtArray) then
          begin
            LSecs := LRes.Arrays['composition_sections'];
            if (LSecs.Count >= 2) and (LSecs.Objects[LSecs.Count - 1].Get('kind', '') = 'outro') then
              LCutFrame := Integer(LSecs.Objects[LSecs.Count - 1].Get('start_frame', Int64(0)));
          end;
        end;
      finally
        LJob.Free;
      end;
    end;
    if (LCutFrame <= LClip.SampleRate) or (LCutFrame >= LTotalFrames) then
      LCutFrame := Max(LClip.SampleRate, (LTotalFrames * 85) div 100);

    SetLength(LTruncSamples, LCutFrame * LCh);
    Move(LSrcSamples[0], LTruncSamples[0], Length(LTruncSamples) * SizeOf(Single));
    { Tiny 3 ms anti-DC-pop edge only (keeps abrupt non-planned cutoff unmistakably audible). }
    LFadeFrames := Min(LCutFrame, Max(1, (LClip.SampleRate * 3) div 1000));
    for I := 0 to LFadeFrames - 1 do
    begin
      LFade := (1.0 * (LFadeFrames - 1 - I)) / (1.0 * Max(1, LFadeFrames));
      LTruncSamples[(LCutFrame - LFadeFrames + I) * LCh] :=
        LTruncSamples[(LCutFrame - LFadeFrames + I) * LCh] * LFade;
      if LCh > 1 then
        LTruncSamples[(LCutFrame - LFadeFrames + I) * LCh + 1] :=
          LTruncSamples[(LCutFrame - LFadeFrames + I) * LCh + 1] * LFade;
    end;
    LTrunc := TAudioClip.Create(LClip.SampleRate, LClip.Channels, LTruncSamples);
    ForceDirectories(ExtractFileDir(LOutPath));
    SaveWavePcm16(LOutPath, LTrunc);

    LLast1sStart := Max(0, LTotalFrames - LClip.SampleRate);
    MeasureSamplesStats(LSrcSamples, LCh, LLast1sStart, LTotalFrames, LPlanFinalRms, LPlanPeak);
    MeasureSamplesStats(LTruncSamples, LCh, Max(0, LCutFrame - LClip.SampleRate), LCutFrame, LTruncFinalRms, LTruncPeak);
    LFS := DefaultFormatSettings;
    LFS.DecimalSeparator := '.';
    WriteLn(Format('PLANNED_SEC=%.3f TRUNCATED_SEC=%.3f PLANNED_FINAL_1S_RMS_DB=%.2f TRUNCATED_FINAL_1S_RMS_DB=%.2f DELTA_DB=%.2f', [
      (1.0 * LTotalFrames) / (1.0 * Max(1, LClip.SampleRate)),
      (1.0 * LCutFrame) / (1.0 * Max(1, LClip.SampleRate)),
      LPlanFinalRms, LTruncFinalRms, LTruncFinalRms - LPlanFinalRms], LFS));
  finally
    LTrunc.Free;
    LClip.Free;
  end;
end;

procedure CmdSaveKeptStyle;
var
  LCatalog, LJobId, LName, LRelId, LRole, LKind, LSrcSpan, LLabel: String;
  LPhraseIdx, LWeight: Integer;
  LLocked: Boolean;
  LWrite, LKeepItem, LSaved: TJSONObject;
  LKeepArr: TJSONArray;
begin
  LCatalog := ExpandFileName(ArgValue('--catalog', ''));
  LJobId := Trim(ArgValue('--job-id', ''));
  LName := Trim(ArgValue('--name', ''));
  LRelId := Trim(ArgValue('--relation-id', ''));
  LRole := LowerCase(Trim(ArgValue('--role', 'lead')));
  LKind := LowerCase(Trim(ArgValue('--kind', 'answer_return')));
  LPhraseIdx := ArgInt('--phrase', -1);
  LWeight := ArgInt('--weight', 6);
  LLocked := ArgBool('--locked', False);
  LSrcSpan := Trim(ArgValue('--source-span', ''));
  LLabel := Trim(ArgValue('--label', 'kept_discovery'));
  if (LCatalog = '') or (LJobId = '') or (LName = '') or (LRelId = '') then
    raise EAudio.Create('save-kept-style requires --catalog, --job-id, --name, --relation-id');

  LKeepItem := TJSONObject.Create([
    'kind', LKind,
    'relation_id', LRelId,
    'role', LRole,
    'phrase_index', LPhraseIdx,
    'weight', LWeight,
    'locked', LLocked,
    'source_span', LSrcSpan,
    'label', LLabel]);
  LKeepArr := TJSONArray.Create([LKeepItem]);
  LWrite := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', LJobId,
    'name', LName]);
  LWrite.Add('keep_relationships', LKeepArr);
  LSaved := nil;
  try
    LSaved := SaveStudioStyle(LCatalog, LWrite);
    WriteLn('SAVED_STYLE_ID=', LSaved.Strings['id']);
    WriteLn('SAVED_STYLE_SHA256=', LSaved.Strings['sha256']);
    WriteLn('SAVED_STYLE_NAME=', LSaved.Strings['name']);
    WriteLn('KEPT_RELATIONSHIP_COUNT=', LSaved.Get('kept_relationship_count', 0));
  finally
    LSaved.Free;
    LWrite.Free;
  end;
end;

procedure CmdExtractCue;
var
  LInputsArg, LOutPath: String;
  LFiles: TStringList;
  LClip, LOutClip: TAudioClip;
  LSrc, LSum: TAudioSamples;
  LStartSec, LEndSec, LRmsDb, LPeakDb: Double;
  LSR, LCh, LStartF, LEndF, LLenF, I, K, LIdx: Integer;
  LFS: TFormatSettings;
  LFsOut: TFileStream;
  LOutSha: String;
begin
  LInputsArg := Trim(ArgValue('--inputs', ArgValue('--in', '')));
  LOutPath := ExpandFileName(ArgValue('--out', ''));
  LStartSec := StrToFloatDef(ArgValue('--start-sec', '0'), 0.0);
  LEndSec := StrToFloatDef(ArgValue('--end-sec', '0'), 0.0);
  if (LInputsArg = '') or (LOutPath = '') then
    raise EAudio.Create('extract-cue requires --inputs (or --in) and --out');

  LFiles := TStringList.Create;
  try
    LFiles.Delimiter := ';';
    LFiles.StrictDelimiter := True;
    LFiles.DelimitedText := LInputsArg;
    if LFiles.Count = 0 then raise EAudio.Create('extract-cue needs at least one input WAV');

    LSR := 0; LCh := 0; LStartF := 0; LEndF := 0; LLenF := 0;
    LSum := nil;
    for K := 0 to LFiles.Count - 1 do
    begin
      LClip := LoadWave(ExpandFileName(Trim(LFiles[K])));
      try
        if K = 0 then
        begin
          LSR := LClip.SampleRate;
          LCh := Max(1, LClip.Channels);
          LStartF := Max(0, Min(LClip.FrameCount - 1, Round(LStartSec * LSR)));
          if LEndSec > LStartSec then
            LEndF := Min(LClip.FrameCount, Round(LEndSec * LSR))
          else
            LEndF := LClip.FrameCount;
          LLenF := Max(1, LEndF - LStartF);
          SetLength(LSum, LLenF * LCh);
          for I := 0 to High(LSum) do LSum[I] := 0.0;
        end;
        LSrc := LClip.CopySamples;
        for I := 0 to Min(LLenF, LClip.FrameCount - LStartF) - 1 do
        begin
          LIdx := (LStartF + I) * LCh;
          LSum[I * LCh] := LSum[I * LCh] + LSrc[LIdx];
          if (LCh > 1) and (LClip.Channels > 1) then
            LSum[I * LCh + 1] := LSum[I * LCh + 1] + LSrc[LIdx + 1];
        end;
      finally
        LClip.Free;
      end;
    end;
    for I := 0 to High(LSum) do
      if LSum[I] > 0.999 then LSum[I] := 0.999
      else if LSum[I] < -0.999 then LSum[I] := -0.999;

    LOutClip := TAudioClip.Create(LSR, LCh, LSum);
    try
      ForceDirectories(ExtractFileDir(LOutPath));
      SaveWavePcm16(LOutPath, LOutClip);
    finally
      LOutClip.Free;
    end;
    MeasureSamplesStats(LSum, LCh, 0, LLenF, LRmsDb, LPeakDb);
    LFsOut := TFileStream.Create(LOutPath, fmOpenRead or fmShareDenyWrite);
    try
      LOutSha := Sha256Stream(LFsOut, LFsOut.Size);
    finally
      LFsOut.Free;
    end;
    LFS := DefaultFormatSettings; LFS.DecimalSeparator := '.';
    WriteLn(Format('CUE_FRAMES=%d SR=%d RMS_DB=%.3f PEAK_DB=%.3f OUT_SHA256=%s',
      [LLenF, LSR, LRmsDb, LPeakDb, LOutSha], LFS));
  finally
    LFiles.Free;
  end;
end;

procedure CmdDiffWav;
var
  LLeftPath, LRightPath, LLSha, LRSha: String;
  LC1, LC2: TAudioClip;
  LS1, LS2: TAudioSamples;
  LStartSec, LEndSec, LSumSq, LRefSq, LMaxAbs, LD, LRmsDiff, LV1, LV2: Double;
  LSR, LCh, LStartF, LEndF, I, LIdx: Integer;
  LStream: TFileStream;
  LFmt: TFormatSettings;
begin
  LLeftPath := ExpandFileName(ArgValue('--left', ''));
  LRightPath := ExpandFileName(ArgValue('--right', ''));
  LStartSec := StrToFloatDef(ArgValue('--start-sec', '0'), 0.0);
  LEndSec := StrToFloatDef(ArgValue('--end-sec', '0'), 0.0);
  if (LLeftPath = '') or (LRightPath = '') then
    raise EAudio.Create('diff-wav requires --left and --right');
  LStream := TFileStream.Create(LLeftPath, fmOpenRead or fmShareDenyWrite);
  try LLSha := Sha256Stream(LStream, LStream.Size); finally LStream.Free; end;
  LStream := TFileStream.Create(LRightPath, fmOpenRead or fmShareDenyWrite);
  try LRSha := Sha256Stream(LStream, LStream.Size); finally LStream.Free; end;

  LC1 := LoadWave(LLeftPath);
  LC2 := LoadWave(LRightPath);
  try
    LSR := LC1.SampleRate;
    LCh := Max(1, Min(LC1.Channels, LC2.Channels));
    LStartF := Max(0, Round(LStartSec * LSR));
    if LEndSec > LStartSec then
      LEndF := Min(Min(LC1.FrameCount, LC2.FrameCount), Round(LEndSec * LSR))
    else
      LEndF := Min(LC1.FrameCount, LC2.FrameCount);
    LS1 := LC1.CopySamples;
    LS2 := LC2.CopySamples;
    LSumSq := 0.0; LRefSq := 0.0; LMaxAbs := 0.0;
    for I := LStartF to LEndF - 1 do
    begin
      LIdx := I * LCh;
      LV1 := LS1[LIdx]; LV2 := LS2[LIdx];
      LD := Abs(LV1 - LV2);
      if LD > LMaxAbs then LMaxAbs := LD;
      LSumSq := LSumSq + Sqr(LV1 - LV2);
      LRefSq := LRefSq + Sqr(LV1);
      if LCh > 1 then
      begin
        LV1 := LS1[LIdx + 1]; LV2 := LS2[LIdx + 1];
        LD := Abs(LV1 - LV2);
        if LD > LMaxAbs then LMaxAbs := LD;
        LSumSq := LSumSq + Sqr(LV1 - LV2);
        LRefSq := LRefSq + Sqr(LV1);
      end;
    end;
    if LRefSq > 1e-12 then LRmsDiff := Sqrt(LSumSq / LRefSq)
    else LRmsDiff := Sqrt(LSumSq / Max(1.0, Double((LEndF - LStartF) * LCh)));
    LFmt := DefaultFormatSettings; LFmt.DecimalSeparator := '.';
    WriteLn(Format('BYTE_IDENTICAL=%s NORM_RMS_DIFF=%.6f MAX_ABS_DIFF=%.6f LEFT_SHA256=%s RIGHT_SHA256=%s',
      [BoolToStr(SameText(LLSha, LRSha), True), LRmsDiff, LMaxAbs, LLSha, LRSha], LFmt));
  finally
    LC2.Free;
    LC1.Free;
  end;
end;

procedure Usage;
begin
  WriteLn('Usage:');
  WriteLn('  pythian.style.experiment learn-window --catalog <dir> --library <dir> --match <substr> --job-id <id> --project-id <id> [options]');
  WriteLn('  pythian.style.experiment run-style --catalog <dir> --style-id <id> --project-id <id> --job-id <id> [options]');
  WriteLn('  pythian.style.experiment save-kept-style --catalog <dir> --job-id <id> --name <childName> --relation-id <relId> [--role lead] [--phrase -1] [--weight 6] [--locked false]');
  WriteLn('  pythian.style.experiment regen-section --catalog <dir> --parent-job <id> --job-id <id> [--section-id <id>|--section-kind <kind>|--section-index <n>] [--parts 0,1,1,0,0,0]');
  WriteLn('  pythian.style.experiment blend-styles --catalog <dir> --left-style <id> --right-style <id> --project-id <id> --job-id <id> [--save-style <name>]');
  WriteLn('  pythian.style.experiment wfc-edit --catalog <dir> --parent-job <id> --script <text> [--job-id <id>] [--seed <n>] [--evaluate-only true|false]');
  WriteLn('  pythian.style.experiment reperform --catalog <dir> --parent-job <id> --job-id <id> [--tone-rig-role 0|1|2 --tone-rig-file <file>] [--bypass-effects true|false]');
  WriteLn('  pythian.style.experiment level-match --in <wav> --out <wav> [--target-rms-db -16.0] [--max-peak-db -1.0]');
  WriteLn('  pythian.style.experiment level-match-group --in <wav1> --in <wav2> [--inputs <a;b>] --out-dir <dir> [--receipt <json>] [--target-rms-db -16.0] [--max-peak-db -1.0]');
  WriteLn('  pythian.style.experiment truncate-control --in <wav> --out <wav> [--catalog <dir> --job-id <id>] [--cut-frame <n>]');
  WriteLn('  pythian.style.experiment extract-cue --inputs <a.wav;b.wav> --start-sec <f> --end-sec <f> --out <wav>');
  WriteLn('  pythian.style.experiment diff-wav --left <a.wav> --right <b.wav> [--start-sec <f> --end-sec <f>]');
end;

var
  LCmd: String;
begin
  try
    if ParamCount < 1 then
    begin
      Usage;
      Halt(2);
    end;
    LCmd := LowerCase(Trim(ParamStr(1)));
    if LCmd = 'learn-window' then
      CmdLearnWindow
    else if LCmd = 'run-style' then
      CmdRunStyle
    else if LCmd = 'save-kept-style' then
      CmdSaveKeptStyle
    else if LCmd = 'regen-section' then
      CmdRegenSection
    else if LCmd = 'blend-styles' then
      CmdBlendStyles
    else if LCmd = 'wfc-edit' then
      CmdWfcEdit
    else if LCmd = 'reperform' then
      CmdReperform
    else if LCmd = 'level-match' then
      CmdLevelMatch
    else if LCmd = 'level-match-group' then
      CmdLevelMatchGroup
    else if LCmd = 'truncate-control' then
      CmdTruncateControl
    else if LCmd = 'extract-cue' then
      CmdExtractCue
    else if LCmd = 'diff-wav' then
      CmdDiffWav
    else
    begin
      Usage;
      Halt(2);
    end;
  except
    on E: Exception do
    begin
      WriteLn(ErrOutput, 'ERROR: ', E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.
