(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.style.pair;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson,
  pythian.audio,
  pythian.music.decisions;

type
  TStylePairDiffKind = (
    spdkMatch,
    spdkTreatmentDiff,
    spdkControlConfound,
    spdkUnknownDefault,
    spdkResultDiff
  );

  TStylePairFieldEntry = record
    FieldName: String;
    Category: String;   { 'treatment', 'source', 'model', 'control', 'renderer', 'result' }
    LeftValue: String;
    RightValue: String;
    Detail: String;
    Kind: TStylePairDiffKind;
  end;
  TStylePairFieldEntries = array of TStylePairFieldEntry;

  TStylePairComparison = record
    Valid: Boolean;
    LeftJobId: String;
    RightJobId: String;
    TreatmentName: String;
    ControlsMatch: Boolean;
    EffectiveControlsMatch: Boolean;
    IsCleanTreatmentPair: Boolean;
    HasUnknownDefaults: Boolean;
    MatchCount: Integer;
    TreatmentDiffCount: Integer;
    ConfoundCount: Integer;
    EffectiveConfoundCount: Integer;
    UnknownDefaultCount: Integer;
    ResultDiffCount: Integer;
    Entries: TStylePairFieldEntries;
    Summary: String;
  end;

  TJournalPartOnsetRow = record
    PartIndex: Integer;
    PartName: String;
    LeftPlanWindow: Integer;
    LeftPlayedWindow: Integer;
    LeftPlanWhole: Integer;
    LeftPlayedWhole: Integer;
    LeftPlanVsPlayedMatched: Integer;
    RightPlanWindow: Integer;
    RightPlayedWindow: Integer;
    RightPlanWhole: Integer;
    RightPlayedWhole: Integer;
    RightPlanVsPlayedMatched: Integer;
    LeftVsRightPlayedMatched: Integer;
    LeftPlayedTimesSec: String;
    RightPlayedTimesSec: String;
  end;

  TJournalRevisionOnsetComparison = record
    Valid: Boolean;
    LeftJobId: String;
    RightJobId: String;
    SampleRate: Integer;
    WindowSeconds: Double;
    ToleranceMs: Double;
    Parts: array[0..5] of TJournalPartOnsetRow;
    Summary: String;
  end;

  TStyleCandidateDiffReport = record
    Valid: Boolean;
    LeftPath: String;
    RightPath: String;
    LeftBytes: Int64;
    RightBytes: Int64;
    LeftRawSha256: String;
    RightRawSha256: String;
    LeftMusicalSha256: String;
    RightMusicalSha256: String;
    LeftCorpusRevision: String;
    RightCorpusRevision: String;
    RawEqual: Boolean;
    MusicalPayloadEqual: Boolean;
    FirstDiffByteOffset: Int64;
    DiffScope: String;       { 'none', 'provenance_only', 'musical_payload' }
    FirstDiffField: String;
    ProvenanceDiffs: String;
    Summary: String;
  end;

function StylePairDiffKindKey(const AKind: TStylePairDiffKind): String;

function CompareStyleCandidateBytes(const ALeftBytes, ARightBytes: TAudioBytes;
  const ALeftLabel: String = '<left>'; const ARightLabel: String = '<right>'): TStyleCandidateDiffReport;
function CompareStyleCandidateFiles(const ALeftPath, ARightPath: String): TStyleCandidateDiffReport;
function EncodeStyleCandidateDiffJSON(const ARep: TStyleCandidateDiffReport): TJSONObject;
function FormatStyleCandidateDiffText(const ARep: TStyleCandidateDiffReport): String;

{ Strictly read-only canonical comparison of two Studio instrumental takes.
  Separates requested treatment (evolution_steps), requested controls,
  effective runtime controls, unknown/unrecorded defaults, and results
  (plan/material/decision/WAV hashes). Ignores incidental job/project IDs and
  object key ordering. Raises EAudio on malformed or incomplete take identities. }
function CompareStudioStyleTakeJSON(
  const ALeftReq, ALeftRes, ALeftStream,
  ARightReq, ARightRes, ARightStream: TJSONObject;
  const ATreatment: String = 'evolution'): TStylePairComparison;

{ Read-only convenience loader reading request.json, result.json (or ReadStudioJob
  event fallback for child takes) and optional instrumental-stream-completed.json
  directly from two saved Studio job folders. Never creates, edits, rates,
  retrains or touches either job directory. }
function CompareStudioStyleTakeJobs(const ACatalogRoot, ALeftJobId,
  ARightJobId: String;
  const ATreatment: String = 'evolution'): TStylePairComparison;

{ Cross-catalog read-only comparison of two saved Studio jobs in distinct
  (or identical) catalog roots, e.g. published main vs branch vs candidate. }
function CompareStudioStyleTakeDirs(const ALeftCatalog, ALeftJobId,
  ARightCatalog, ARightJobId: String;
  const ATreatment: String = 'evolution'): TStylePairComparison;

function EncodeStylePairComparisonJSON(const AComp: TStylePairComparison): TJSONObject;
function FormatStylePairComparisonText(const AComp: TStylePairComparison): String;

{ Pure-Pascal logical-vs-performed per-part onset correspondence comparison
  across two takes (reusable on arbitrary decision streams or saved Studio jobs). }
function CompareDecisionJournalStreams(
  const ALeftPlan, ALeftPlayed, ARightPlan, ARightPlayed: TStream;
  const ALeftLabel, ARightLabel: String;
  const ASampleRate: Integer = 48000;
  const AWindowSeconds: Double = 14.0;
  const AToleranceMs: Double = 50.0): TJournalRevisionOnsetComparison;

function CompareStudioJobOnsets(
  const ALeftCatalog, ALeftJobId, ARightCatalog, ARightJobId: String;
  const AWindowSeconds: Double = 14.0;
  const AToleranceMs: Double = 50.0): TJournalRevisionOnsetComparison;

function EncodeJournalOnsetComparisonJSON(const AComp: TJournalRevisionOnsetComparison): TJSONObject;
function FormatJournalOnsetComparisonText(const AComp: TJournalRevisionOnsetComparison): String;

implementation

uses
  Math,
  StrUtils,
  SysUtils,
  pythian.chord,
  pythian.hash,
  pythian.tools.json,
  pythian.tools.listen.assets,
  pythian.wfc.semantic.style,
  pythian.tools.studio.decisions,
  pythian.tools.studio.instrumental.config,
  pythian.tools.studio.jobs;

const
  COmitted = '<omitted>';
  CUnknown = '<unknown>';

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise EAudio.Create(AMessage);
end;

function StylePairDiffKindKey(const AKind: TStylePairDiffKind): String;
begin
  case AKind of
    spdkMatch: Result := 'match';
    spdkTreatmentDiff: Result := 'treatment_diff';
    spdkControlConfound: Result := 'control_confound';
    spdkUnknownDefault: Result := 'unknown_default';
    spdkResultDiff: Result := 'result_diff';
  else
    Result := 'unknown';
  end;
end;

function CanonicalScalarJSON(const AData: TJSONData): String;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  LKeys: TStringList;
  I: Integer;
  LSb: String;
  LF: Double;
begin
  if AData = nil then Exit(COmitted);
  case AData.JSONType of
    jtNull: Result := 'null';
    jtBoolean:
      if AData.AsBoolean then Result := 'true' else Result := 'false';
    jtNumber:
      begin
        LF := AData.AsFloat;
        if IsNan(LF) or IsInfinite(LF) then
          raise EAudio.Create('Non-finite number in Studio take receipt');
        if Frac(LF) = 0.0 then
          Result := IntToStr(AData.AsInt64)
        else
          Result := FloatToStr(Round(LF * 1000000.0) / 1000000.0);
      end;
    jtString:
      Result := '"' + StringReplace(AData.AsString, '"', '\"', [rfReplaceAll]) + '"';
    jtArray:
      begin
        LArr := TJSONArray(AData);
        LSb := '[';
        for I := 0 to LArr.Count - 1 do
        begin
          if I > 0 then LSb := LSb + ',';
          LSb := LSb + CanonicalScalarJSON(LArr.Items[I]);
        end;
        Result := LSb + ']';
      end;
    jtObject:
      begin
        LObj := TJSONObject(AData);
        LKeys := TStringList.Create;
        try
          LKeys.CaseSensitive := True;
          for I := 0 to LObj.Count - 1 do
            LKeys.Add(LObj.Names[I]);
          LKeys.Sort;
          LSb := '{';
          for I := 0 to LKeys.Count - 1 do
          begin
            if I > 0 then LSb := LSb + ',';
            LSb := LSb + '"' + LKeys[I] + '":' + CanonicalScalarJSON(LObj.Find(LKeys[I]));
          end;
          Result := LSb + '}';
        finally
          LKeys.Free;
        end;
      end;
  else
    Result := AData.AsJSON;
  end;
end;

function RequireIntField(const AObj: TJSONObject; const AKey: String;
  const AMin, AMax: Int64; const ALabel: String): Int64;
var
  LN: TJSONData;
begin
  LN := AObj.Find(AKey);
  Need((LN <> nil) and (LN.JSONType = jtNumber) and (Frac(LN.AsFloat) = 0.0),
    ALabel + ': expected integer for ' + AKey);
  Result := LN.AsInt64;
  Need((Result >= AMin) and (Result <= AMax),
    ALabel + ': out-of-range integer for ' + AKey);
end;

function RequireNonEmptyStrField(const AObj: TJSONObject; const AKey, ALabel: String): String;
var
  LN: TJSONData;
begin
  LN := AObj.Find(AKey);
  Need((LN <> nil) and (LN.JSONType = jtString) and (Trim(LN.AsString) <> ''),
    ALabel + ': missing non-empty string for ' + AKey);
  Result := Trim(LN.AsString);
end;

function IsHex64(const AValue: String): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := Length(AValue) = 64;
  if not Result then Exit;
  for I := 1 to 64 do
  begin
    C := AValue[I];
    if not (((C >= '0') and (C <= '9')) or
            ((C >= 'a') and (C <= 'f')) or
            ((C >= 'A') and (C <= 'F'))) then
      Exit(False);
  end;
end;

function RequireHex64Field(const AObj: TJSONObject; const AKey, ALabel: String): String;
begin
  Result := LowerCase(RequireNonEmptyStrField(AObj, AKey, ALabel));
  Need(IsHex64(Result), ALabel + ': ' + AKey + ' must be a 64-hex SHA-256 digest');
end;

function ValidateStyleSourceIdentity(const AStyleSrc: TJSONObject; const ALabel: String): String;
var
  LKind, LId, LSha, LPId, LPSha, LParentsStr: String;
  LParents: TJSONArray;
  LP: TJSONObject;
  I: Integer;
begin
  Need(AStyleSrc <> nil, ALabel + ': style_source object required');
  LKind := LowerCase(Trim(AStyleSrc.Get('kind', '')));
  if LKind = 'blend' then
  begin
    LSha := RequireHex64Field(AStyleSrc, 'sha256', ALabel + '.style_source');
    Need((AStyleSrc.Find('parents') <> nil) and (AStyleSrc.Find('parents').JSONType = jtArray) and
         (AStyleSrc.Arrays['parents'].Count >= 2),
      ALabel + '.style_source: blend requires parents array with at least two parent styles');
    LParents := AStyleSrc.Arrays['parents'];
    LParentsStr := '';
    for I := 0 to LParents.Count - 1 do
    begin
      Need(LParents[I].JSONType = jtObject,
        ALabel + '.style_source.parents[' + IntToStr(I) + ']: parent must be an object');
      LP := LParents.Objects[I];
      LPId := RequireNonEmptyStrField(LP, 'id', ALabel + '.style_source.parents[' + IntToStr(I) + ']');
      LPSha := RequireHex64Field(LP, 'sha256', ALabel + '.style_source.parents[' + IntToStr(I) + ']');
      if I > 0 then LParentsStr := LParentsStr + ',';
      LParentsStr := LParentsStr + LPId + ':' + LPSha;
    end;
    Result := 'style_source:blend|' + LSha + '|parents=[' + LParentsStr + ']';
    Exit;
  end;
  LId := RequireNonEmptyStrField(AStyleSrc, 'id', ALabel + '.style_source');
  LSha := RequireHex64Field(AStyleSrc, 'sha256', ALabel + '.style_source');
  Result := 'style_source:' + LId + '|' + LSha;
end;

function ExtractCanonicalPlaylistSources(const AReq: TJSONObject;
  const ALabel: String): String;
var
  LSnap, LPl, LItem, LClip: TJSONObject;
  LItems, LClips, LCls: TJSONArray;
  LRows, LClipRows, LClsList: TStringList;
  I, J, K: Integer;
  LKind, LId, LSnapSha, LExtent, LRow, LClipStr: String;
  LSR, LFrames, LInf, LStartF, LEndF: Int64;
  LInc: Boolean;
begin
  if (AReq.Find('project_snapshot') = nil) or
     (AReq.Find('project_snapshot').JSONType <> jtObject) then
  begin
    if (AReq.Find('style_source') <> nil) and (AReq.Find('style_source').JSONType = jtObject) then
      Exit(ValidateStyleSourceIdentity(AReq.Objects['style_source'], ALabel));
    raise EAudio.Create(ALabel + ': missing project_snapshot and style_source identity');
  end;
  LSnap := AReq.Objects['project_snapshot'];
  if (Trim(AReq.Get('kind', '')) = 'instrumental_style') and
     (AReq.Find('style_source') is TJSONObject) and
     ((LSnap.Find('playlist') = nil) or not (LSnap.Find('playlist') is TJSONObject) or
      (LSnap.Objects['playlist'].Find('items') = nil) or
      not (LSnap.Objects['playlist'].Find('items') is TJSONArray) or
      (LSnap.Objects['playlist'].Arrays['items'].Count = 0)) then
    Exit(ValidateStyleSourceIdentity(AReq.Objects['style_source'], ALabel));
  Need((LSnap.Find('playlist') <> nil) and (LSnap.Find('playlist').JSONType = jtObject),
    ALabel + ': project_snapshot missing playlist object');
  LPl := LSnap.Objects['playlist'];
  Need((LPl.Find('items') <> nil) and (LPl.Find('items').JSONType = jtArray),
    ALabel + ': playlist missing items array');
  LItems := LPl.Arrays['items'];
  Need(LItems.Count > 0, ALabel + ': playlist contains zero source items');

  LRows := TStringList.Create;
  try
    LRows.CaseSensitive := True;
    for I := 0 to LItems.Count - 1 do
    begin
      Need(LItems[I].JSONType = jtObject, ALabel + ': playlist item must be an object');
      LItem := LItems.Objects[I];
      LKind := RequireNonEmptyStrField(LItem, 'kind', ALabel + '.playlist[' + IntToStr(I) + ']');
      LId := RequireNonEmptyStrField(LItem, 'id', ALabel + '.playlist[' + IntToStr(I) + ']');
      LSnapSha := RequireHex64Field(LItem, 'snapshot_sha256', ALabel + '.playlist[' + IntToStr(I) + ']');
      LSR := RequireIntField(LItem, 'sample_rate', 8000, 384000, ALabel + '.playlist[' + IntToStr(I) + ']');
      LFrames := RequireIntField(LItem, 'frame_count', 1, High(Int64) div 2, ALabel + '.playlist[' + IntToStr(I) + ']');
      LInf := RequireIntField(LItem, 'influence', 0, 1000, ALabel + '.playlist[' + IntToStr(I) + ']');
      LExtent := RequireNonEmptyStrField(LItem, 'extent', ALabel + '.playlist[' + IntToStr(I) + ']');
      Need((LExtent = 'whole') or (LExtent = 'clips'),
        ALabel + '.playlist[' + IntToStr(I) + ']: unsupported extent ' + LExtent);

      LClipRows := TStringList.Create;
      LClsList := TStringList.Create;
      try
        LClipRows.CaseSensitive := True;
        LClsList.CaseSensitive := True;
        if (LItem.Find('classifications') <> nil) and (LItem.Find('classifications').JSONType = jtArray) then
        begin
          LCls := LItem.Arrays['classifications'];
          for K := 0 to LCls.Count - 1 do
            if LCls[K].JSONType = jtString then LClsList.Add(LowerCase(Trim(LCls.Strings[K])));
          LClsList.Sort;
        end;
        if LExtent = 'clips' then
        begin
          Need((LItem.Find('clips') <> nil) and (LItem.Find('clips').JSONType = jtArray) and
               (LItem.Arrays['clips'].Count > 0),
            ALabel + '.playlist[' + IntToStr(I) + ']: clips extent requires clips array');
          LClips := LItem.Arrays['clips'];
          for J := 0 to LClips.Count - 1 do
          begin
            Need(LClips[J].JSONType = jtObject, ALabel + ': clip must be object');
            LClip := LClips.Objects[J];
            LStartF := RequireIntField(LClip, 'start_frame', 0, LFrames - 1, ALabel + '.clip');
            LEndF := RequireIntField(LClip, 'end_frame', 1, LFrames, ALabel + '.clip');
            Need(LEndF > LStartF, ALabel + ': clip end_frame must exceed start_frame');
            Need((LClip.Find('included') <> nil) and (LClip.Find('included').JSONType = jtBoolean),
              ALabel + ': clip missing boolean included flag');
            LInc := LClip.Booleans['included'];
            if LInc then
            begin
              LClipStr := IntToStr(LStartF) + '..' + IntToStr(LEndF);
              LClipRows.Add(LClipStr);
            end;
          end;
          Need(LClipRows.Count > 0,
            ALabel + '.playlist[' + IntToStr(I) + ']: clips extent requires at least one included=true clip');
          LClipRows.Sort;
        end
        else
          LClipRows.Add('0..' + IntToStr(LFrames));

        LRow := LKind + '|' + LId + '|snap=' + LSnapSha + '|sr=' + IntToStr(LSR) +
          '|frames=' + IntToStr(LFrames) + '|weight=' + IntToStr(LInf) +
          '|extent=' + LExtent + '|spans=[' + LClipRows.CommaText + ']' +
          '|tags=[' + LClsList.CommaText + ']';
        LRows.Add(LRow);
      finally
        LClsList.Free;
        LClipRows.Free;
      end;
    end;
    LRows.Sort;
    Result := LRows.DelimitedText;
  finally
    LRows.Free;
  end;
end;

function GetInstrumentalSettingsObj(const AReq: TJSONObject): TJSONObject;
begin
  Result := nil;
  if AReq = nil then Exit;
  if AReq.Find('instrumental') is TJSONObject then
    Result := AReq.Objects['instrumental']
  else if (AReq.Find('style_source') is TJSONObject) and
          (AReq.Objects['style_source'].Find('settings') is TJSONObject) then
    Result := AReq.Objects['style_source'].Objects['settings'];
end;

function GetMultiGraphObj(const AReq: TJSONObject): TJSONObject;
begin
  Result := nil;
  if AReq = nil then Exit;
  if AReq.Find('multi_graph') is TJSONObject then
    Result := AReq.Objects['multi_graph']
  else if (AReq.Find('instrumental') is TJSONObject) and
          (AReq.Objects['instrumental'].Find('multi_graph') is TJSONObject) then
    Result := AReq.Objects['instrumental'].Objects['multi_graph'];
end;

procedure ValidateRequestIdentity(const AReq: TJSONObject; const ALabel: String);
var
  LSeeds, LLevels, LInsts: TJSONArray;
  LInst, LMg: TJSONObject;
  I: Integer;
  LKind, LS: String;
begin
  Need(AReq <> nil, ALabel + ': request.json is required');
  RequireNonEmptyStrField(AReq, 'format', ALabel);
  LKind := RequireNonEmptyStrField(AReq, 'kind', ALabel);
  RequireIntField(AReq, 'duration_ms', 1, 86400000, ALabel);
  Need((AReq.Find('seeds') <> nil) and (AReq.Find('seeds').JSONType = jtArray) and
       (AReq.Arrays['seeds'].Count > 0), ALabel + ': seeds array required');
  LSeeds := AReq.Arrays['seeds'];
  for I := 0 to LSeeds.Count - 1 do
    Need((LSeeds[I].JSONType = jtNumber) and (Frac(LSeeds[I].AsFloat) = 0.0),
      ALabel + ': seeds must contain whole integers');

  if LKind = 'instrumental_style' then
  begin
    Need((AReq.Find('style_source') <> nil) and (AReq.Find('style_source').JSONType = jtObject),
      ALabel + ': instrumental_style requires style_source object');
    ValidateStyleSourceIdentity(AReq.Objects['style_source'], ALabel);
  end
  else
  begin
    Need((AReq.Find('instrumental') <> nil) and (AReq.Find('instrumental').JSONType = jtObject),
      ALabel + ': instrumental settings object required');
    if (AReq.Find('style_source') <> nil) and (AReq.Find('style_source').JSONType = jtObject) then
      ValidateStyleSourceIdentity(AReq.Objects['style_source'], ALabel);
  end;
  LInst := GetInstrumentalSettingsObj(AReq);
  if LInst <> nil then
  begin
    if LInst.Find('levels') <> nil then
    begin
      Need((LInst.Find('levels').JSONType = jtArray) and (LInst.Arrays['levels'].Count = 6),
        ALabel + ': instrumental.levels must contain 6 numbers');
      LLevels := LInst.Arrays['levels'];
      for I := 0 to 5 do
        Need((LLevels[I].JSONType = jtNumber) and (Frac(LLevels[I].AsFloat) = 0.0) and
             (LLevels[I].AsInt64 >= 0) and (LLevels[I].AsInt64 <= 200),
          ALabel + ': instrumental.levels entry out of range');
    end;
    if LInst.Find('instruments') <> nil then
    begin
      Need((LInst.Find('instruments').JSONType = jtArray) and (LInst.Arrays['instruments'].Count = 3),
        ALabel + ': instrumental.instruments must contain 3 names');
      LInsts := LInst.Arrays['instruments'];
      for I := 0 to 2 do
        Need((LInsts[I].JSONType = jtString) and (Trim(LInsts.Strings[I]) <> ''),
          ALabel + ': instrumental.instruments entry must be non-empty string');
    end;
  end;
  if (AReq.Find('multi_graph') <> nil) and not (AReq.Find('multi_graph') is TJSONObject) then
    raise EAudio.Create(ALabel + ': multi_graph must be an object');
  if (AReq.Find('instrumental') is TJSONObject) and
     (AReq.Objects['instrumental'].Find('multi_graph') <> nil) and
     not (AReq.Objects['instrumental'].Find('multi_graph') is TJSONObject) then
    raise EAudio.Create(ALabel + ': instrumental.multi_graph must be an object');
  LMg := GetMultiGraphObj(AReq);
  if LMg <> nil then
  begin
    if LMg.Find('evolution_steps') <> nil then
      RequireIntField(LMg, 'evolution_steps', 0, 10, ALabel + '.multi_graph');
    if LMg.Find('physical_strings') <> nil then
      Need(LMg.Find('physical_strings').JSONType = jtBoolean,
        ALabel + '.multi_graph.physical_strings must be boolean');
    if LMg.Find('physical_drums') <> nil then
      StudioPhysicalDrumsMode(LMg); { raises EAudio on invalid value }
    if LMg.Find('physical_quality') <> nil then
    begin
      Need(LMg.Find('physical_quality').JSONType = jtString,
        ALabel + '.multi_graph.physical_quality must be text');
      LS := LowerCase(Trim(LMg.Strings['physical_quality']));
      Need((LS = '') or (LS = 'auto') or (LS = 'draft') or (LS = 'studio') or (LS = 'luthiery'),
        ALabel + '.multi_graph: invalid physical_quality ' + LS);
    end;
  end;
end;

function NormalizePhysicalDrumsVal(const AMg: TJSONObject): String;
begin
  if (AMg = nil) or (AMg.Find('physical_drums') = nil) then Exit(COmitted);
  Result := StudioPhysicalDrumsMode(AMg);
end;

function NormalizePhysicalQualityVal(const AMg: TJSONObject): String;
begin
  if (AMg = nil) or (AMg.Find('physical_quality') = nil) then Exit(COmitted);
  Result := LowerCase(Trim(AMg.Strings['physical_quality']));
  if Result = '' then Result := 'auto';
end;

function GetFieldVal(const AObj: TJSONObject; const AKey: String): String;
var
  LN: TJSONData;
begin
  if AObj = nil then Exit(COmitted);
  LN := AObj.Find(AKey);
  if LN = nil then Exit(COmitted);
  Result := CanonicalScalarJSON(LN);
end;

function GetDirectionsBridgeSwitchVal(const AMg: TJSONObject): String;
var
  LDir, LSw: TJSONData;
begin
  if AMg = nil then Exit('false');
  LDir := AMg.Find('directions');
  if LDir = nil then Exit('false');
  if LDir.JSONType <> jtObject then Exit(CUnknown);
  LSw := TJSONObject(LDir).Find('disable_relationship_bridge');
  if LSw = nil then Exit('false');
  if LSw.JSONType = jtBoolean then
  begin
    if LSw.AsBoolean then Exit('true') else Exit('false');
  end;
  Result := CanonicalScalarJSON(LSw);
end;

function GetDirectionsOtherVal(const AMg: TJSONObject): String;
var
  LDir: TJSONData;
  LObj: TJSONObject;
  LKeys: TStringList;
  I: Integer;
  LSb: String;
begin
  if AMg = nil then Exit('{}');
  LDir := AMg.Find('directions');
  if LDir = nil then Exit('{}');
  if LDir.JSONType <> jtObject then Exit(CanonicalScalarJSON(LDir));
  LObj := TJSONObject(LDir);
  LKeys := TStringList.Create;
  try
    LKeys.CaseSensitive := True;
    for I := 0 to LObj.Count - 1 do
      if LObj.Names[I] <> 'disable_relationship_bridge' then
        LKeys.Add(LObj.Names[I]);
    LKeys.Sort;
    LSb := '{';
    for I := 0 to LKeys.Count - 1 do
    begin
      if I > 0 then LSb := LSb + ',';
      LSb := LSb + '"' + LKeys[I] + '":' + CanonicalScalarJSON(LObj.Find(LKeys[I]));
    end;
    Result := LSb + '}';
  finally
    LKeys.Free;
  end;
end;

function GetResultShaField(const ARes: TJSONObject; const AKey: String): String;
var
  LN: TJSONData;
begin
  if ARes = nil then Exit(CUnknown);
  LN := ARes.Find(AKey);
  if LN = nil then Exit(CUnknown);
  if LN.JSONType = jtString then Exit(Trim(LN.AsString));
  if (LN.JSONType = jtObject) and (TJSONObject(LN).Find('sha256') is TJSONString) then
    Exit(Trim(TJSONObject(LN).Strings['sha256']));
  Result := CanonicalScalarJSON(LN);
end;

function GetOutputWavSha(const ARes: TJSONObject): String;
var
  LArr: TJSONArray;
  LO: TJSONObject;
begin
  if (ARes = nil) or not (ARes.Find('outputs') is TJSONArray) then Exit(CUnknown);
  LArr := ARes.Arrays['outputs'];
  if (LArr.Count = 0) or not (LArr[0] is TJSONObject) then Exit(CUnknown);
  LO := LArr.Objects[0];
  if LO.Find('wav_sha256') is TJSONString then Exit(Trim(LO.Strings['wav_sha256']));
  if LO.Find('sha256') is TJSONString then Exit(Trim(LO.Strings['sha256']));
  Result := CUnknown;
end;

function GetEffectiveEvoSteps(const ARes, AStream: TJSONObject): String;
var
  LEvo: TJSONObject;
begin
  LEvo := nil;
  if (ARes <> nil) and (ARes.Find('evolution') is TJSONObject) then
    LEvo := ARes.Objects['evolution']
  else if (AStream <> nil) and (AStream.Find('evolution') is TJSONObject) then
    LEvo := AStream.Objects['evolution'];
  if LEvo <> nil then
    Exit('requested=' + IntToStr(LEvo.Get('steps_requested', 0)) +
         ',completed=' + IntToStr(LEvo.Get('steps_completed', 0)));
  if (ARes <> nil) or (AStream <> nil) then
    Exit('requested=0,completed=0');
  Result := CUnknown;
end;

function GetEffectivePhysicalSummary(const ARes: TJSONObject;
  const AField: String): String;
var
  LPh, LDr: TJSONObject;
begin
  if (ARes = nil) or not (ARes.Find('physical_modeling') is TJSONObject) then
    Exit(CUnknown);
  LPh := ARes.Objects['physical_modeling'];
  if AField = 'strings_enabled' then
    Exit(CanonicalScalarJSON(LPh.Find('enabled')));
  if AField = 'quality' then
    Exit(LowerCase(Trim(LPh.Get('quality', ''))) + '@' + IntToStr(LPh.Get('sim_rate_hz', 0)) + 'Hz');
  if AField = 'drums' then
  begin
    if not (LPh.Find('drums') is TJSONObject) then Exit(CUnknown);
    LDr := LPh.Objects['drums'];
    Exit('enabled=' + CanonicalScalarJSON(LDr.Find('enabled')) +
         ',engine=' + Trim(LDr.Get('engine_mode', '')) +
         ',kit=' + Trim(LDr.Get('kit', '')) +
         ',rate=' + IntToStr(LDr.Get('sim_rate_hz', 0)));
  end;
  Result := CUnknown;
end;

function GetIsolationField(const AStream: TJSONObject; const AKey: String): String;
begin
  if (AStream = nil) or not (AStream.Find('isolation') is TJSONObject) then
    Exit(CUnknown);
  if AStream.Objects['isolation'].Find(AKey) = nil then
    Exit(CUnknown);
  Result := CanonicalScalarJSON(AStream.Objects['isolation'].Find(AKey));
end;

function GetIsolationFieldOptional(const AStream: TJSONObject; const AKey: String): String;
begin
  if (AStream = nil) or not (AStream.Find('isolation') is TJSONObject) then
    Exit(COmitted);
  if AStream.Objects['isolation'].Find(AKey) = nil then
    Exit(COmitted);
  Result := CanonicalScalarJSON(AStream.Objects['isolation'].Find(AKey));
end;

function GetEffectiveBarClocks(const ARes, AStream: TJSONObject): String;
var
  LPg, LB: TJSONObject;
  LBars: TJSONArray;
  LD: TJSONData;
  I, LMinBpm, LMaxBpm, LBpm: Integer;
  LS0, LS1: Double;
  LSeq: String;
begin
  Result := CUnknown;
  LPg := nil;
  if (ARes <> nil) and (ARes.Find('production_graph') is TJSONObject) then
    LPg := ARes.Objects['production_graph']
  else if (AStream <> nil) and (AStream.Find('production_graph') is TJSONObject) then
    LPg := AStream.Objects['production_graph'];
  if (LPg = nil) or not (LPg.Find('bars') is TJSONArray) then Exit;
  LBars := LPg.Arrays['bars'];
  if LBars.Count = 0 then Exit;
  LMinBpm := 9999;
  LMaxBpm := 0;
  LSeq := '';
  for I := 0 to LBars.Count - 1 do
  begin
    if not (LBars[I] is TJSONObject) then Exit(CUnknown);
    LB := LBars.Objects[I];
    LD := LB.Find('bar_bpm');
    if (LD = nil) or (LD.JSONType <> jtNumber) then Exit(CUnknown);
    LBpm := Round(LD.AsFloat);
    if LBpm <= 0 then Exit(CUnknown);
    LD := LB.Find('tempo_scale_start');
    if (LD = nil) or (LD.JSONType <> jtNumber) then Exit(CUnknown);
    LS0 := LD.AsFloat;
    LD := LB.Find('tempo_scale_end');
    if (LD = nil) or (LD.JSONType <> jtNumber) then Exit(CUnknown);
    LS1 := LD.AsFloat;
    if (LS0 <= 0.0) or (LS1 <= 0.0) then Exit(CUnknown);
    if LBpm < LMinBpm then LMinBpm := LBpm;
    if LBpm > LMaxBpm then LMaxBpm := LBpm;
    if I > 0 then LSeq := LSeq + ',';
    LSeq := LSeq + Format('%d(%.3f->%.3f)', [LBpm, LS0, LS1]);
  end;
  if LMinBpm = 9999 then Exit(CUnknown);
  Result := Format('bars=%d min=%d max=%d seq=[%s]', [LBars.Count, LMinBpm, LMaxBpm, LSeq]);
end;

function GetEffectiveVoiceRoutes(const ARes, AStream: TJSONObject): String;
var
  LPg, LB: TJSONObject;
  LBars: TJSONArray;
  I, LRunStart: Integer;
  LBass, LHarm, LLead, LKit, LAux, LRoute, LCurRun, LOut: String;
  LD: TJSONData;
begin
  Result := CUnknown;
  LPg := nil;
  if (ARes <> nil) and (ARes.Find('production_graph') is TJSONObject) then
    LPg := ARes.Objects['production_graph']
  else if (AStream <> nil) and (AStream.Find('production_graph') is TJSONObject) then
    LPg := AStream.Objects['production_graph'];
  if (LPg = nil) or not (LPg.Find('bars') is TJSONArray) then Exit;
  LBars := LPg.Arrays['bars'];
  if LBars.Count = 0 then Exit;
  LOut := '';
  LCurRun := '';
  LRunStart := 0;
  for I := 0 to LBars.Count - 1 do
  begin
    if not (LBars[I] is TJSONObject) then Exit(CUnknown);
    LB := LBars.Objects[I];
    LD := LB.Find('orch_bass');
    if (LD = nil) or (LD.JSONType <> jtString) or (Trim(LD.AsString) = '') then Exit(CUnknown);
    LBass := Trim(LD.AsString);
    LD := LB.Find('orch_harmony');
    if (LD = nil) or (LD.JSONType <> jtString) or (Trim(LD.AsString) = '') then Exit(CUnknown);
    LHarm := Trim(LD.AsString);
    LD := LB.Find('orch_lead');
    if (LD = nil) or (LD.JSONType <> jtString) or (Trim(LD.AsString) = '') then Exit(CUnknown);
    LLead := Trim(LD.AsString);
    LD := LB.Find('perc_kit');
    if (LD = nil) or (LD.JSONType <> jtString) or (Trim(LD.AsString) = '') then Exit(CUnknown);
    LKit := Trim(LD.AsString);
    LD := LB.Find('aux_perc');
    if (LD = nil) or (LD.JSONType <> jtString) then Exit(CUnknown);
    LAux := Trim(LD.AsString);
    if LAux = '' then LAux := 'none';
    LRoute := Format('bass=%s|harm=%s|lead=%s|kit=%s|aux=%s',
      [LBass, LHarm, LLead, LKit, LAux]);
    if I = 0 then
    begin
      LCurRun := LRoute;
      LRunStart := 0;
    end
    else if LRoute <> LCurRun then
    begin
      if LOut <> '' then LOut := LOut + '; ';
      LOut := LOut + Format('b%d..%d:%s', [LRunStart, I - 1, LCurRun]);
      LCurRun := LRoute;
      LRunStart := I;
    end;
  end;
  if LCurRun = '' then Exit(CUnknown);
  if LOut <> '' then LOut := LOut + '; ';
  LOut := LOut + Format('b%d..%d:%s', [LRunStart, LBars.Count - 1, LCurRun]);
  Result := LOut;
end;

function GetEffectivePercussionKit(const ARes, AStream: TJSONObject): String;
var
  LPg, LB, LPh, LDr: TJSONObject;
  LBars: TJSONArray;
  LUnique: TStringList;
  I: Integer;
  LKit, LPhysKit: String;
  LD: TJSONData;
begin
  Result := CUnknown;
  LPhysKit := '';
  if (ARes <> nil) and (ARes.Find('physical_modeling') is TJSONObject) then
  begin
    LPh := ARes.Objects['physical_modeling'];
    if LPh.Find('drums') is TJSONObject then
    begin
      LDr := LPh.Objects['drums'];
      LPhysKit := Trim(LDr.Get('kit', ''));
    end;
  end;
  LPg := nil;
  if (ARes <> nil) and (ARes.Find('production_graph') is TJSONObject) then
    LPg := ARes.Objects['production_graph']
  else if (AStream <> nil) and (AStream.Find('production_graph') is TJSONObject) then
    LPg := AStream.Objects['production_graph'];
  LUnique := TStringList.Create;
  try
    LUnique.CaseSensitive := True;
    LUnique.Sorted := True;
    LUnique.Duplicates := dupIgnore;
    if (LPg <> nil) and (LPg.Find('bars') is TJSONArray) then
    begin
      LBars := LPg.Arrays['bars'];
      for I := 0 to LBars.Count - 1 do
      begin
        if not (LBars[I] is TJSONObject) then Continue;
        LB := LBars.Objects[I];
        LD := LB.Find('perc_kit');
        if (LD <> nil) and (LD.JSONType = jtString) and (Trim(LD.AsString) <> '') then
          LUnique.Add(Trim(LD.AsString));
      end;
    end;
    if (LUnique.Count = 0) and (LPhysKit = '') then Exit(CUnknown);
    LUnique.Sort;
    LKit := '';
    for I := 0 to LUnique.Count - 1 do
    begin
      if I > 0 then LKit := LKit + ',';
      LKit := LKit + LUnique[I];
    end;
    if LKit <> '' then
      Result := 'bars=[' + LKit + ']'
    else
      Result := 'phys=' + LPhysKit;
  finally
    LUnique.Free;
  end;
end;

function GetEffectiveAuxPercussion(const ARes, AStream: TJSONObject): String;
var
  LPg, LB: TJSONObject;
  LBars: TJSONArray;
  LUnique: TStringList;
  I: Integer;
  LAux: String;
  LD: TJSONData;
begin
  Result := CUnknown;
  LPg := nil;
  if (ARes <> nil) and (ARes.Find('production_graph') is TJSONObject) then
    LPg := ARes.Objects['production_graph']
  else if (AStream <> nil) and (AStream.Find('production_graph') is TJSONObject) then
    LPg := AStream.Objects['production_graph'];
  if (LPg = nil) or not (LPg.Find('bars') is TJSONArray) then Exit;
  LBars := LPg.Arrays['bars'];
  if LBars.Count = 0 then Exit;
  LUnique := TStringList.Create;
  try
    LUnique.CaseSensitive := True;
    LUnique.Sorted := True;
    LUnique.Duplicates := dupIgnore;
    for I := 0 to LBars.Count - 1 do
    begin
      if not (LBars[I] is TJSONObject) then Exit(CUnknown);
      LB := LBars.Objects[I];
      LD := LB.Find('aux_perc');
      if (LD = nil) or (LD.JSONType <> jtString) then Exit(CUnknown);
      LAux := Trim(LD.AsString);
      if LAux = '' then LAux := 'none';
      LUnique.Add(LAux);
    end;
    if LUnique.Count = 0 then Exit(CUnknown);
    LUnique.Sort;
    Result := '';
    for I := 0 to LUnique.Count - 1 do
    begin
      if I > 0 then Result := Result + ',';
      Result := Result + LUnique[I];
    end;
  finally
    LUnique.Free;
  end;
end;

function GetEffectiveSourceIdentity(const AReq, ARes: TJSONObject): String;
var
  LSrcs: TJSONArray;
  LSrc, LPar: TJSONObject;
  LRows: TStringList;
  I: Integer;
  LSha, LRow: String;
  LSr, LF0, LF1, LOrig0, LOrig1: Int64;
begin
  Result := CUnknown;
  if ARes = nil then Exit;
  LSrcs := nil;
  if ARes.Find('sources') is TJSONArray then
    LSrcs := ARes.Arrays['sources']
  else if ARes.Find('used_sources') is TJSONArray then
    LSrcs := ARes.Arrays['used_sources'];
  if (LSrcs <> nil) and (LSrcs.Count > 0) then
  begin
    LRows := TStringList.Create;
    try
      LRows.CaseSensitive := True;
      for I := 0 to LSrcs.Count - 1 do
      begin
        if not (LSrcs[I] is TJSONObject) then Continue;
        LSrc := LSrcs.Objects[I];
        LSha := LowerCase(Trim(LSrc.Get('source_sha256', LSrc.Get('id', ''))));
        if LSha = '' then Continue;
        LSr := LSrc.Get('sample_rate', Int64(0));
        LF0 := LSrc.Get('start_frame', Int64(0));
        LF1 := LSrc.Get('end_frame', Int64(0));
        LOrig0 := LSrc.Get('original_start_frame', Int64(-1));
        LOrig1 := LSrc.Get('original_end_frame', Int64(-1));
        LRow := Format('%s@%d:%d..%d', [LSha, LSr, LF0, LF1]);
        if (LOrig0 >= 0) and (LOrig1 > LOrig0) then
          LRow := LRow + Format('(orig=%d..%d)', [LOrig0, LOrig1]);
        if LSrc.Find('parent') is TJSONObject then
        begin
          LPar := LSrc.Objects['parent'];
          if Trim(LPar.Get('parent_snapshot_sha256', '')) <> '' then
            LRow := LRow + '|par=' + LowerCase(Trim(LPar.Get('parent_snapshot_sha256', ''))) +
              ':' + IntToStr(LPar.Get('start_frame', Int64(0))) + '..' +
              IntToStr(LPar.Get('end_frame', Int64(0)));
        end;
        LRows.Add(LRow);
      end;
      if LRows.Count > 0 then
      begin
        LRows.Sort;
        Result := '';
        for I := 0 to LRows.Count - 1 do
        begin
          if I > 0 then Result := Result + ';';
          Result := Result + LRows[I];
        end;
        Exit;
      end;
    finally
      LRows.Free;
    end;
  end;
  if (ARes.Find('sources') is TJSONObject) then
  begin
    LSrc := ARes.Objects['sources'];
    LSha := LowerCase(Trim(LSrc.Get('source_sha256', LSrc.Get('id', ''))));
    if LSha <> '' then
    begin
      Result := Format('%s@%d:%d..%d', [LSha, LSrc.Get('sample_rate', Int64(0)),
        LSrc.Get('start_frame', Int64(0)), LSrc.Get('end_frame', Int64(0))]);
      if (LSrc.Get('original_start_frame', Int64(-1)) >= 0) and
         (LSrc.Get('original_end_frame', Int64(-1)) > LSrc.Get('original_start_frame', Int64(-1))) then
        Result := Result + Format('(orig=%d..%d)', [
          LSrc.Get('original_start_frame', Int64(0)),
          LSrc.Get('original_end_frame', Int64(0))]);
      Exit;
    end;
  end;
  if (AReq <> nil) and (Trim(AReq.Get('kind', '')) = 'instrumental_style') and
     (AReq.Find('style_source') is TJSONObject) then
    Result := ValidateStyleSourceIdentity(AReq.Objects['style_source'], 'effective');
end;

function CompareStudioStyleTakeJSON(
  const ALeftReq, ALeftRes, ALeftStream,
  ARightReq, ARightRes, ARightStream: TJSONObject;
  const ATreatment: String): TStylePairComparison;
var
  LLInst, LRInst, LLMg, LRMg, LLStyle, LRStyle: TJSONObject;
  LLSet, LRSet: TJSONObject;
  LTreatMode, LBridgeEffL, LBridgeEffR: String;
  LIsEvoTreat, LIsBridgeTreat, LIsSeedTreat, LIsPhysTreat, LIsRevTreat: Boolean;

  procedure AddEntry(const AField, ACat, ALVal, ARVal, ADetail: String;
    const AKind: TStylePairDiffKind);
  var
    N: Integer;
  begin
    N := Length(Result.Entries);
    SetLength(Result.Entries, N + 1);
    Result.Entries[N].FieldName := AField;
    Result.Entries[N].Category := ACat;
    Result.Entries[N].LeftValue := ALVal;
    Result.Entries[N].RightValue := ARVal;
    Result.Entries[N].Detail := ADetail;
    Result.Entries[N].Kind := AKind;
    case AKind of
      spdkMatch: Inc(Result.MatchCount);
      spdkTreatmentDiff: Inc(Result.TreatmentDiffCount);
      spdkControlConfound:
        begin
          Inc(Result.ConfoundCount);
          if Pos('effective.', AField) = 1 then
            Inc(Result.EffectiveConfoundCount);
        end;
      spdkUnknownDefault: Inc(Result.UnknownDefaultCount);
      spdkResultDiff: Inc(Result.ResultDiffCount);
    end;
  end;

  procedure CompareControl(const AField, ACat, ALVal, ARVal: String;
    const AIsTreatment: Boolean = False; const AOmittedIsUnknown: Boolean = False);
  begin
    if (ALVal = CUnknown) or (ARVal = CUnknown) then
    begin
      AddEntry(AField, ACat, ALVal, ARVal,
        'Missing runtime evidence on one or both takes; cannot verify equality',
        spdkUnknownDefault);
      Exit;
    end;
    if ALVal = ARVal then
    begin
      if (ALVal = COmitted) and AOmittedIsUnknown then
        AddEntry(AField, ACat, ALVal, ARVal,
          'Omitted on both requests with no effective echo; default parity unverified',
          spdkUnknownDefault)
      else
        AddEntry(AField, ACat, ALVal, ARVal, 'Equal', spdkMatch);
      Exit;
    end;
    if AIsTreatment then
      AddEntry(AField, ACat, ALVal, ARVal, 'Declared treatment differs', spdkTreatmentDiff)
    else if ((ALVal = COmitted) or (ARVal = COmitted)) and AOmittedIsUnknown then
      AddEntry(AField, ACat, ALVal, ARVal,
        'Explicit on one take and omitted/default on the other (unverified default confound)',
        spdkUnknownDefault)
    else
      AddEntry(AField, ACat, ALVal, ARVal,
        'Non-treatment control differs; confounds isolated attribution',
        spdkControlConfound);
  end;

  procedure CompareResult(const AField, ALVal, ARVal: String);
  begin
    if (ALVal = CUnknown) and (ARVal = CUnknown) then
      AddEntry(AField, 'result', ALVal, ARVal, 'Not recorded on either take', spdkUnknownDefault)
    else if ALVal = ARVal then
      AddEntry(AField, 'result', ALVal, ARVal, 'Identical output artifact/metric', spdkMatch)
    else
      AddEntry(AField, 'result', ALVal, ARVal, 'Output/plan changed', spdkResultDiff);
  end;

  function EffectiveSettingsObj(const ARes: TJSONObject): TJSONObject;
  begin
    Result := nil;
    if (ARes <> nil) and (ARes.Find('settings') is TJSONObject) then
      Result := ARes.Objects['settings'];
  end;

  function GetGraphSeed(const ARes: TJSONObject; const AGraphKey: String): String;
  begin
    if (ARes <> nil) and (ARes.Find(AGraphKey) is TJSONObject) and
       (ARes.Objects[AGraphKey].Find('seed') <> nil) then
      Result := CanonicalScalarJSON(ARes.Objects[AGraphKey].Find('seed'))
    else
      Result := CUnknown;
  end;

  function GetEvoMutated(const ARes, AStream: TJSONObject): String;
  var
    LEvo: TJSONObject;
  begin
    LEvo := nil;
    if (ARes <> nil) and (ARes.Find('evolution') is TJSONObject) then
      LEvo := ARes.Objects['evolution']
    else if (AStream <> nil) and (AStream.Find('evolution') is TJSONObject) then
      LEvo := AStream.Objects['evolution'];
    if LEvo = nil then Exit('0/0');
    Result := IntToStr(LEvo.Get('total_cells_mutated', 0)) + '/' +
              IntToStr(LEvo.Get('total_cells', 0)) +
              ' (g2=' + IntToStr(LEvo.Get('graph2_bars_mutated', 0)) +
              ',g3=' + IntToStr(LEvo.Get('graph3_phrases_mutated', 0)) +
              ',g4=' + IntToStr(LEvo.Get('graph4_bars_mutated', 0)) + ')';
  end;

  function GetEffectiveBridgeEnabled(const ARes, AStream: TJSONObject): String;
  begin
    if (ARes <> nil) and (ARes.Find('relationship_bridge_enabled') <> nil) then
      Exit(CanonicalScalarJSON(ARes.Find('relationship_bridge_enabled')));
    if (AStream <> nil) and (AStream.Find('relationship_bridge_enabled') <> nil) then
      Exit(CanonicalScalarJSON(AStream.Find('relationship_bridge_enabled')));
    Result := CUnknown;
  end;

begin
  Result := Default(TStylePairComparison);
  LTreatMode := LowerCase(Trim(ATreatment));
  if LTreatMode = '' then LTreatMode := 'evolution';
  Need((LTreatMode = 'evolution') or (LTreatMode = 'bridge') or (LTreatMode = 'seed') or
       (LTreatMode = 'physical') or (LTreatMode = 'revision'),
    'Unsupported compare-pair treatment axis: ' + ATreatment + ' (expected evolution, bridge, seed, physical, or revision)');
  LIsEvoTreat := LTreatMode = 'evolution';
  LIsBridgeTreat := LTreatMode = 'bridge';
  LIsSeedTreat := LTreatMode = 'seed';
  LIsPhysTreat := LTreatMode = 'physical';
  LIsRevTreat := LTreatMode = 'revision';
  if LIsBridgeTreat then Result.TreatmentName := 'relationship_bridge'
  else if LIsSeedTreat then Result.TreatmentName := 'seed'
  else if LIsPhysTreat then Result.TreatmentName := 'physical_rendering'
  else if LIsRevTreat then Result.TreatmentName := 'revision'
  else Result.TreatmentName := 'evolution_steps';

  ValidateRequestIdentity(ALeftReq, 'left');
  ValidateRequestIdentity(ARightReq, 'right');

  Result.LeftJobId := Trim(ALeftReq.Get('job_id', '<left>'));
  Result.RightJobId := Trim(ARightReq.Get('job_id', '<right>'));

  LLInst := GetInstrumentalSettingsObj(ALeftReq);
  LRInst := GetInstrumentalSettingsObj(ARightReq);
  LLMg := GetMultiGraphObj(ALeftReq);
  LRMg := GetMultiGraphObj(ARightReq);
  LLSet := EffectiveSettingsObj(ALeftRes);
  LRSet := EffectiveSettingsObj(ARightRes);

  { 1. Evolution axis (treatment under evolution; control under bridge/seed) }
  CompareControl('requested.evolution_steps',
    IfThen(LIsEvoTreat, 'treatment', 'control'),
    GetFieldVal(LLMg, 'evolution_steps'), GetFieldVal(LRMg, 'evolution_steps'), LIsEvoTreat, False);
  CompareControl('effective.evolution_steps',
    IfThen(LIsEvoTreat, 'treatment', 'control'),
    GetEffectiveEvoSteps(ALeftRes, ALeftStream),
    GetEffectiveEvoSteps(ARightRes, ARightStream), LIsEvoTreat, False);

  { 2. Source snapshots, included frame windows, and influence weights }
  CompareControl('requested.kind', 'source',
    Trim(ALeftReq.Strings['kind']), Trim(ARightReq.Strings['kind']));
  CompareControl('requested.playlist_sources', 'source',
    ExtractCanonicalPlaylistSources(ALeftReq, 'left'),
    ExtractCanonicalPlaylistSources(ARightReq, 'right'));

  LLStyle := nil;
  LRStyle := nil;
  if ALeftReq.Find('style_source') is TJSONObject then LLStyle := ALeftReq.Objects['style_source'];
  if ARightReq.Find('style_source') is TJSONObject then LRStyle := ARightReq.Objects['style_source'];
  if (LLStyle <> nil) or (LRStyle <> nil) then
    CompareControl('requested.style_source', 'source',
      CanonicalScalarJSON(LLStyle), CanonicalScalarJSON(LRStyle));
  CompareControl('effective.source_identity', 'source',
    GetEffectiveSourceIdentity(ALeftReq, ALeftRes),
    GetEffectiveSourceIdentity(ARightReq, ARightRes));

  { 3. Learned model identity }
  CompareControl('effective.model_sha256', 'model',
    GetResultShaField(ALeftRes, 'model_sha256'),
    GetResultShaField(ARightRes, 'model_sha256'));
  CompareControl('effective.style_candidate_sha256', 'model',
    GetResultShaField(ALeftRes, 'style_candidate'),
    GetResultShaField(ARightRes, 'style_candidate'));

  { 4. Core generation controls (duration, seed, tempo, tonic, instruments, levels) }
  CompareControl('requested.duration_ms', 'control',
    GetFieldVal(ALeftReq, 'duration_ms'), GetFieldVal(ARightReq, 'duration_ms'));
  CompareControl('requested.seeds',
    IfThen(LIsSeedTreat, 'treatment', 'control'),
    GetFieldVal(ALeftReq, 'seeds'), GetFieldVal(ARightReq, 'seeds'), LIsSeedTreat, False);
  CompareControl('requested.tempo_bpm', 'control',
    GetFieldVal(LLInst, 'tempo_bpm'), GetFieldVal(LRInst, 'tempo_bpm'));
  CompareControl('effective.tempo_bpm', 'control',
    GetFieldVal(LLSet, 'tempo_bpm'), GetFieldVal(LRSet, 'tempo_bpm'));
  CompareControl('requested.tonic', 'control',
    GetFieldVal(LLInst, 'tonic'), GetFieldVal(LRInst, 'tonic'));
  CompareControl('requested.cells', 'control',
    GetFieldVal(LLInst, 'cells'), GetFieldVal(LRInst, 'cells'));
  CompareControl('requested.instruments', 'control',
    GetFieldVal(LLInst, 'instruments'), GetFieldVal(LRInst, 'instruments'));
  CompareControl('effective.instruments', 'control',
    GetFieldVal(LLSet, 'instruments'), GetFieldVal(LRSet, 'instruments'));
  CompareControl('requested.levels', 'control',
    GetFieldVal(LLInst, 'levels'), GetFieldVal(LRInst, 'levels'));
  CompareControl('effective.levels', 'control',
    GetFieldVal(LLSet, 'levels'), GetFieldVal(LRSet, 'levels'));

  { 5. Rendering & physical engine controls (explicitly separating requested vs effective!) }
  CompareControl('requested.physical_strings',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    GetFieldVal(LLMg, 'physical_strings'), GetFieldVal(LRMg, 'physical_strings'), LIsPhysTreat, False);
  CompareControl('effective.physical_strings',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    GetEffectivePhysicalSummary(ALeftRes, 'strings_enabled'),
    GetEffectivePhysicalSummary(ARightRes, 'strings_enabled'), LIsPhysTreat, False);

  CompareControl('requested.physical_drums',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    NormalizePhysicalDrumsVal(LLMg), NormalizePhysicalDrumsVal(LRMg), LIsPhysTreat, False);
  CompareControl('effective.physical_drums',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    GetEffectivePhysicalSummary(ALeftRes, 'drums'),
    GetEffectivePhysicalSummary(ARightRes, 'drums'), LIsPhysTreat, False);

  CompareControl('requested.physical_quality',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    NormalizePhysicalQualityVal(LLMg), NormalizePhysicalQualityVal(LRMg), LIsPhysTreat, False);
  CompareControl('effective.physical_quality',
    IfThen(LIsPhysTreat, 'treatment', 'renderer'),
    GetEffectivePhysicalSummary(ALeftRes, 'quality'),
    GetEffectivePhysicalSummary(ARightRes, 'quality'), LIsPhysTreat, False);

  { 6. Multi-graph & isolation overrides (surface unknown defaults honestly when unlogged) }
  CompareControl('requested.percussion_kit', 'control',
    GetFieldVal(LLMg, 'percussion_kit'), GetFieldVal(LRMg, 'percussion_kit'));
  CompareControl('effective.percussion_kit', 'control',
    GetEffectivePercussionKit(ALeftRes, ALeftStream),
    GetEffectivePercussionKit(ARightRes, ARightStream));
  CompareControl('requested.orchestration_mode', 'control',
    GetFieldVal(LLMg, 'orchestration_mode'), GetFieldVal(LRMg, 'orchestration_mode'));
  CompareControl('requested.aux_percussion', 'control',
    GetFieldVal(LLMg, 'aux_percussion'), GetFieldVal(LRMg, 'aux_percussion'));
  CompareControl('effective.aux_percussion', 'control',
    GetEffectiveAuxPercussion(ALeftRes, ALeftStream),
    GetEffectiveAuxPercussion(ARightRes, ARightStream));
  CompareControl('requested.drum_rig', 'renderer',
    GetFieldVal(LLMg, 'drum_rig'), GetFieldVal(LRMg, 'drum_rig'));
  CompareControl('requested.tone_rigs', 'renderer',
    GetFieldVal(LLInst, 'tone_rigs'), GetFieldVal(LRInst, 'tone_rigs'));
  CompareControl('requested.adaptive_timbre_enabled', 'control',
    GetFieldVal(LLMg, 'adaptive_timbre_enabled'), GetFieldVal(LRMg, 'adaptive_timbre_enabled'));
  CompareControl('requested.adaptive_timbre_pct', 'control',
    GetFieldVal(LLMg, 'adaptive_timbre_pct'), GetFieldVal(LRMg, 'adaptive_timbre_pct'));
  { Finding 7: Isolate disable_relationship_bridge from all other direction fields
    so unrelated direction mutations (e.g. replies='through') are always checked as
    experimental controls even under --treatment bridge. }
  CompareControl('requested.directions.disable_relationship_bridge',
    IfThen(LIsBridgeTreat, 'treatment', 'control'),
    GetDirectionsBridgeSwitchVal(LLMg), GetDirectionsBridgeSwitchVal(LRMg), LIsBridgeTreat, False);
  CompareControl('requested.directions.other', 'control',
    GetDirectionsOtherVal(LLMg), GetDirectionsOtherVal(LRMg));
  LBridgeEffL := GetEffectiveBridgeEnabled(ALeftRes, ALeftStream);
  LBridgeEffR := GetEffectiveBridgeEnabled(ARightRes, ARightStream);
  if LIsBridgeTreat or (LBridgeEffL <> CUnknown) or (LBridgeEffR <> CUnknown) then
    CompareControl('effective.relationship_bridge_enabled',
      IfThen(LIsBridgeTreat, 'treatment', 'control'),
      LBridgeEffL, LBridgeEffR, LIsBridgeTreat, False);
  CompareControl('requested.production_pins', 'control',
    GetFieldVal(LLMg, 'production_pins'), GetFieldVal(LRMg, 'production_pins'));
  CompareControl('requested.phrase_pins', 'control',
    GetFieldVal(LLMg, 'phrase_pins'), GetFieldVal(LRMg, 'phrase_pins'));
  if (ALeftReq.Find('style_blend') <> nil) or (ARightReq.Find('style_blend') <> nil) then
    CompareControl('requested.style_blend', 'control',
      GetFieldVal(ALeftReq, 'style_blend'), GetFieldVal(ARightReq, 'style_blend'))
  else
    CompareControl('requested.style_blend', 'control',
      GetFieldVal(LLMg, 'style_blend'), GetFieldVal(LRMg, 'style_blend'));
  CompareControl('requested.vocal_mode', 'control',
    GetFieldVal(LLMg, 'vocal_mode'), GetFieldVal(LRMg, 'vocal_mode'));
  CompareControl('requested.harmonic_clash_guard', 'control',
    GetFieldVal(LLMg, 'harmonic_clash_guard'), GetFieldVal(LRMg, 'harmonic_clash_guard'));
  CompareControl('effective.harmonic_clash_guard', 'control',
    GetIsolationField(ALeftStream, 'harmonic_clash_guard'),
    GetIsolationField(ARightStream, 'harmonic_clash_guard'));
  CompareControl('effective.disable_learned_groove', 'control',
    GetIsolationField(ALeftStream, 'disable_learned_groove'),
    GetIsolationField(ARightStream, 'disable_learned_groove'));
  CompareControl('effective.disable_learned_motifs', 'control',
    GetIsolationField(ALeftStream, 'disable_learned_motifs'),
    GetIsolationField(ARightStream, 'disable_learned_motifs'));
  CompareControl('effective.disable_dynamic_voices', 'control',
    GetIsolationField(ALeftStream, 'disable_dynamic_voices'),
    GetIsolationField(ARightStream, 'disable_dynamic_voices'));
  CompareControl('requested.pin_tempo_bpm', 'control',
    GetFieldVal(LLMg, 'pin_tempo_bpm'), GetFieldVal(LRMg, 'pin_tempo_bpm'));
  CompareControl('effective.pin_flat_tempo_map', 'control',
    GetIsolationFieldOptional(ALeftStream, 'pin_flat_tempo_map'),
    GetIsolationFieldOptional(ARightStream, 'pin_flat_tempo_map'));
  CompareControl('effective.match_phrase_backing', 'control',
    GetIsolationField(ALeftStream, 'match_phrase_backing'),
    GetIsolationField(ARightStream, 'match_phrase_backing'));
  CompareControl('effective.bar_clocks', 'control',
    GetEffectiveBarClocks(ALeftRes, ALeftStream),
    GetEffectiveBarClocks(ARightRes, ARightStream));
  CompareControl('effective.actual_voice_routes', 'renderer',
    GetEffectiveVoiceRoutes(ALeftRes, ALeftStream),
    GetEffectiveVoiceRoutes(ARightRes, ARightStream));

  { 7. Results (always classified separately from experimental controls!) }
  CompareResult('result.plan_sha256',
    GetResultShaField(ALeftRes, 'plan_sha256'),
    GetResultShaField(ARightRes, 'plan_sha256'));
  CompareResult('result.material_sha256',
    GetResultShaField(ALeftRes, 'material_sha256'),
    GetResultShaField(ARightRes, 'material_sha256'));
  CompareResult('result.decisions_sha256',
    GetResultShaField(ALeftRes, 'decisions'),
    GetResultShaField(ARightRes, 'decisions'));
  CompareResult('result.performed_decisions_sha256',
    GetResultShaField(ALeftRes, 'performed_decisions'),
    GetResultShaField(ARightRes, 'performed_decisions'));
  CompareResult('result.output_wav_sha256',
    GetOutputWavSha(ALeftRes), GetOutputWavSha(ARightRes));
  CompareResult('result.production_graph_seed',
    GetGraphSeed(ALeftRes, 'production_graph'),
    GetGraphSeed(ARightRes, 'production_graph'));
  CompareResult('result.phrase_graph_seed',
    GetGraphSeed(ALeftRes, 'phrase_graph'),
    GetGraphSeed(ARightRes, 'phrase_graph'));
  CompareResult('result.evolution_mutations',
    GetEvoMutated(ALeftRes, ALeftStream),
    GetEvoMutated(ARightRes, ARightStream));

  Result.Valid := True;
  Result.HasUnknownDefaults := Result.UnknownDefaultCount > 0;
  Result.ControlsMatch := (Result.ConfoundCount = 0) and (not Result.HasUnknownDefaults);
  Result.EffectiveControlsMatch := (Result.EffectiveConfoundCount = 0) and (not Result.HasUnknownDefaults);
  if LIsRevTreat then
    Result.IsCleanTreatmentPair := Result.ControlsMatch
  else
    Result.IsCleanTreatmentPair := Result.ControlsMatch and (Result.TreatmentDiffCount > 0) and
      ((not LIsBridgeTreat) or ((LBridgeEffL <> CUnknown) and (LBridgeEffR <> CUnknown) and (LBridgeEffL <> LBridgeEffR)));

  if LIsRevTreat and Result.ControlsMatch then
    Result.Summary := Format(
      'CLEAN REVISION PAIR (identical requested & effective controls: %d matched, 0 confounds, 0 unknowns, %d result diffs)',
      [Result.MatchCount, Result.ResultDiffCount])
  else if Result.IsCleanTreatmentPair then
    Result.Summary := Format(
      'CLEAN TREATMENT PAIR (%s differs; %d controls matched, 0 confounds, 0 unknowns, %d result diffs)',
      [Result.TreatmentName, Result.MatchCount, Result.ResultDiffCount])
  else if Result.ControlsMatch and (Result.TreatmentDiffCount = 0) then
    Result.Summary := Format(
      'IDENTICAL CONTROLS (%d matched, 0 treatment diffs, 0 confounds, 0 unknowns, %d result diffs)',
      [Result.MatchCount, Result.ResultDiffCount])
  else
    Result.Summary := Format(
      'CONFOUNDED / INCOMPLETE PAIR (%d treatment diffs, %d control confounds [%d effective], %d unknown defaults, %d result diffs)',
      [Result.TreatmentDiffCount, Result.ConfoundCount, Result.EffectiveConfoundCount,
       Result.UnknownDefaultCount, Result.ResultDiffCount]);
end;

function CompareStudioStyleTakeDirs(const ALeftCatalog, ALeftJobId,
  ARightCatalog, ARightJobId: String;
  const ATreatment: String): TStylePairComparison;
var
  LLDir, LRDir, LPath: String;
  LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, LWrap: TJSONObject;
  LScL, LScR, LPysgL, LPysgR: String;
  LScDiff: TStyleCandidateDiffReport;
  LI, LN: Integer;
  LIsRev: Boolean;
begin
  LLDir := StudioJobDirectory(ALeftCatalog, ALeftJobId);
  LRDir := StudioJobDirectory(ARightCatalog, ARightJobId);
  LLReq := nil; LLRes := nil; LLStr := nil;
  LRReq := nil; LRRes := nil; LRStr := nil;
  try
    LPath := LLDir + PathDelim + 'request.json';
    Need(FileExists(LPath), 'Left job request.json not found');
    LLReq := ReadStudioJSON(LPath);
    LPath := LLDir + PathDelim + 'result.json';
    if FileExists(LPath) then LLRes := ReadStudioJSON(LPath)
    else
    begin
      LWrap := nil;
      try
        LWrap := ReadStudioJob(ALeftCatalog, ALeftJobId);
        if (LWrap <> nil) and (LWrap.Find('results') is TJSONObject) then
          LLRes := TJSONObject(LWrap.Objects['results'].Clone);
      except
        FreeAndNil(LLRes);
      end;
      LWrap.Free;
    end;
    LPath := LLDir + PathDelim + 'instrumental-stream-completed.json';
    if FileExists(LPath) then LLStr := ReadStudioJSON(LPath);

    LPath := LRDir + PathDelim + 'request.json';
    Need(FileExists(LPath), 'Right job request.json not found');
    LRReq := ReadStudioJSON(LPath);
    LPath := LRDir + PathDelim + 'result.json';
    if FileExists(LPath) then LRRes := ReadStudioJSON(LPath)
    else
    begin
      LWrap := nil;
      try
        LWrap := ReadStudioJob(ARightCatalog, ARightJobId);
        if (LWrap <> nil) and (LWrap.Find('results') is TJSONObject) then
          LRRes := TJSONObject(LWrap.Objects['results'].Clone);
      except
        FreeAndNil(LRRes);
      end;
      LWrap.Free;
    end;
    LPath := LRDir + PathDelim + 'instrumental-stream-completed.json';
    if FileExists(LPath) then LRStr := ReadStudioJSON(LPath);

    Result := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, ATreatment);

    { R8-05: When effective.style_candidate_sha256 differs and both .pysg files exist on disk,
      decode both semantic styles to distinguish provenance-only metadata drift (e.g., catalog
      discovery_revision / clip_id) from any real musical payload change. Always preserve both
      raw hashes verbatim. }
    LScL := GetResultShaField(LLRes, 'style_candidate');
    LScR := GetResultShaField(LRRes, 'style_candidate');
    if (LScL <> '') and (LScR <> '') and (LScL <> COmitted) and (LScR <> COmitted) and
       (LScL <> CUnknown) and (LScR <> CUnknown) and (not SameText(LScL, LScR)) then
    begin
      LPysgL := IncludeTrailingPathDelimiter(ListeningAssetDirectory(ALeftCatalog)) + 'styles' + PathDelim + LScL + '.pysg';
      LPysgR := IncludeTrailingPathDelimiter(ListeningAssetDirectory(ARightCatalog)) + 'styles' + PathDelim + LScR + '.pysg';
      if FileExists(LPysgL) and FileExists(LPysgR) then
      begin
        LScDiff := CompareStyleCandidateFiles(LPysgL, LPysgR);
        if LScDiff.Valid then
        begin
          { Append explicit decoded musical-payload hash and diff-scope rows }
          LN := Length(Result.Entries);
          SetLength(Result.Entries, LN + 2);
          Result.Entries[LN].FieldName := 'effective.style_candidate_musical_sha256';
          Result.Entries[LN].Category := 'model';
          Result.Entries[LN].LeftValue := LScDiff.LeftMusicalSha256;
          Result.Entries[LN].RightValue := LScDiff.RightMusicalSha256;
          if LScDiff.MusicalPayloadEqual then
          begin
            Result.Entries[LN].Kind := spdkMatch;
            Result.Entries[LN].Detail := 'Decoded musical payload identical (providers, runs, tokens, weights, source audio & geometry, sounds, recipe)';
            Inc(Result.MatchCount);
          end
          else
          begin
            Result.Entries[LN].Kind := spdkControlConfound;
            Result.Entries[LN].Detail := 'Decoded musical payload differs: ' + LScDiff.FirstDiffField;
            Inc(Result.ConfoundCount);
            Inc(Result.EffectiveConfoundCount);
          end;

          Result.Entries[LN + 1].FieldName := 'effective.style_candidate_diff_scope';
          Result.Entries[LN + 1].Category := 'model';
          Result.Entries[LN + 1].LeftValue := LScDiff.DiffScope;
          Result.Entries[LN + 1].RightValue := Format('first_byte=%d', [LScDiff.FirstDiffByteOffset]);
          if LScDiff.DiffScope = 'provenance_only' then
          begin
            Result.Entries[LN + 1].Kind := spdkResultDiff;
            Result.Entries[LN + 1].Detail := LScDiff.FirstDiffField +
              IfThen(LScDiff.ProvenanceDiffs <> '', ' [' + LScDiff.ProvenanceDiffs + ']', '');
            Inc(Result.ResultDiffCount);

            { Reclassify raw style_candidate_sha256 from confound to annotated metadata diff
              while keeping both raw hashes verbatim in LeftValue/RightValue }
            for LI := 0 to LN - 1 do
              if (Result.Entries[LI].FieldName = 'effective.style_candidate_sha256') and
                 (Result.Entries[LI].Kind = spdkControlConfound) then
              begin
                Result.Entries[LI].Kind := spdkResultDiff;
                Result.Entries[LI].Detail := Format(
                  'Raw .pysg hashes differ strictly in catalog provenance metadata (first byte=%d, %s); decoded musical payload is 100%% identical (%s)',
                  [LScDiff.FirstDiffByteOffset, LScDiff.FirstDiffField, Copy(LScDiff.LeftMusicalSha256, 1, 12)]);
                if Result.ConfoundCount > 0 then Dec(Result.ConfoundCount);
                if Result.EffectiveConfoundCount > 0 then Dec(Result.EffectiveConfoundCount);
                Inc(Result.ResultDiffCount);
                Break;
              end;

            { Recompute aggregate flags & summary after provenance-only resolution }
            LIsRev := LowerCase(Trim(ATreatment)) = 'revision';
            Result.ControlsMatch := (Result.ConfoundCount = 0) and (not Result.HasUnknownDefaults);
            Result.EffectiveControlsMatch := (Result.EffectiveConfoundCount = 0) and (not Result.HasUnknownDefaults);
            if LIsRev then
              Result.IsCleanTreatmentPair := Result.ControlsMatch
            else
              Result.IsCleanTreatmentPair := Result.ControlsMatch and (Result.TreatmentDiffCount > 0);
            if LIsRev and Result.ControlsMatch then
              Result.Summary := Format(
                'CLEAN REVISION PAIR (identical requested & effective controls: %d matched, 0 confounds, 0 unknowns, %d result diffs)',
                [Result.MatchCount, Result.ResultDiffCount])
            else if Result.IsCleanTreatmentPair then
              Result.Summary := Format(
                'CLEAN TREATMENT PAIR (%s differs; %d controls matched, 0 confounds, 0 unknowns, %d result diffs)',
                [Result.TreatmentName, Result.MatchCount, Result.ResultDiffCount])
            else if Result.ControlsMatch and (Result.TreatmentDiffCount = 0) then
              Result.Summary := Format(
                'IDENTICAL CONTROLS (%d matched, 0 treatment diffs, 0 confounds, 0 unknowns, %d result diffs)',
                [Result.MatchCount, Result.ResultDiffCount])
            else
              Result.Summary := Format(
                'CONFOUNDED / INCOMPLETE PAIR (%d treatment diffs, %d control confounds [%d effective], %d unknown defaults, %d result diffs)',
                [Result.TreatmentDiffCount, Result.ConfoundCount, Result.EffectiveConfoundCount,
                 Result.UnknownDefaultCount, Result.ResultDiffCount]);
          end
          else
          begin
            Result.Entries[LN + 1].Kind := spdkControlConfound;
            Result.Entries[LN + 1].Detail := 'Musical payload differs: ' + LScDiff.FirstDiffField;
          end;
        end;
      end;
    end;
  finally
    LRStr.Free;
    LRRes.Free;
    LRReq.Free;
    LLStr.Free;
    LLRes.Free;
    LLReq.Free;
  end;
end;

function CompareStudioStyleTakeJobs(const ACatalogRoot, ALeftJobId,
  ARightJobId: String; const ATreatment: String): TStylePairComparison;
begin
  Result := CompareStudioStyleTakeDirs(ACatalogRoot, ALeftJobId, ACatalogRoot, ARightJobId, ATreatment);
end;

function EncodeStylePairComparisonJSON(const AComp: TStylePairComparison): TJSONObject;
var
  LArr: TJSONArray;
  LRow: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.style.pair.v1');
  Result.Add('valid', AComp.Valid);
  Result.Add('left_job_id', AComp.LeftJobId);
  Result.Add('right_job_id', AComp.RightJobId);
  Result.Add('treatment_name', AComp.TreatmentName);
  Result.Add('controls_match', AComp.ControlsMatch);
  Result.Add('effective_controls_match', AComp.EffectiveControlsMatch);
  Result.Add('is_clean_treatment_pair', AComp.IsCleanTreatmentPair);
  Result.Add('has_unknown_defaults', AComp.HasUnknownDefaults);
  Result.Add('match_count', AComp.MatchCount);
  Result.Add('treatment_diff_count', AComp.TreatmentDiffCount);
  Result.Add('confound_count', AComp.ConfoundCount);
  Result.Add('effective_confound_count', AComp.EffectiveConfoundCount);
  Result.Add('unknown_default_count', AComp.UnknownDefaultCount);
  Result.Add('result_diff_count', AComp.ResultDiffCount);
  Result.Add('summary', AComp.Summary);
  LArr := TJSONArray.Create;
  for I := 0 to High(AComp.Entries) do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('field', AComp.Entries[I].FieldName);
    LRow.Add('category', AComp.Entries[I].Category);
    LRow.Add('kind', StylePairDiffKindKey(AComp.Entries[I].Kind));
    LRow.Add('left', AComp.Entries[I].LeftValue);
    LRow.Add('right', AComp.Entries[I].RightValue);
    LRow.Add('detail', AComp.Entries[I].Detail);
    LArr.Add(LRow);
  end;
  Result.Add('entries', LArr);
end;

function FormatStylePairComparisonText(const AComp: TStylePairComparison): String;
var
  I: Integer;
  LSb: TStringList;
begin
  LSb := TStringList.Create;
  try
    LSb.Add('Style Pair Comparison: ' + AComp.LeftJobId + ' vs ' + AComp.RightJobId);
    LSb.Add('Summary: ' + AComp.Summary);
    LSb.Add('--- Non-matching / Confounded / Unknown Fields ---');
    for I := 0 to High(AComp.Entries) do
      if AComp.Entries[I].Kind <> spdkMatch then
        LSb.Add(Format('  [%s] %s (%s): left=%s | right=%s -- %s',
          [StylePairDiffKindKey(AComp.Entries[I].Kind),
           AComp.Entries[I].FieldName,
           AComp.Entries[I].Category,
           AComp.Entries[I].LeftValue,
           AComp.Entries[I].RightValue,
           AComp.Entries[I].Detail]));
    Result := LSb.Text;
  finally
    LSb.Free;
  end;
end;

type
  TInt64Frames = array of Int64;
  TPartOnsetFrames = array[0..5] of TInt64Frames;

const
  CJournalPartNames: array[0..5] of String = ('bass', 'harmony', 'lead', 'kick', 'snare', 'hat');

procedure ExtractJournalAttackFrames(const AStream: TStream; out AOut: TPartOnsetFrames);
var
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LFrame: Int64;
  I, K, N: Integer;
begin
  AOut := Default(TPartOnsetFrames);
  if AStream = nil then Exit;
  AStream.Position := 0;
  LReader := TMusicDecisionReader.Create(AStream);
  try
    while LReader.TryNext(LChunk) do
    begin
      LFrame := LChunk.StartFrame;
      for I := 0 to High(LChunk.Cells) do
      begin
        for K := 0 to Min(5, High(LChunk.Cells[I].Parts)) do
          if LChunk.Cells[I].Parts[K].Action = caAttack then
          begin
            N := Length(AOut[K]);
            SetLength(AOut[K], N + 1);
            AOut[K][N] := LFrame;
          end;
        Inc(LFrame, LChunk.Cells[I].FrameCount);
      end;
    end;
  finally
    LReader.Free;
  end;
end;

function CountOnsetsInWindow(const AFrames: TInt64Frames; const AWinFrames: Int64): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(AFrames) do
    if AFrames[I] < AWinFrames then
      Inc(Result);
end;

function CountMatchedOnsets(const ALeft, ARight: TInt64Frames; const ATolFrames: Int64): Integer;
var
  I, J: Integer;
begin
  Result := 0;
  J := 0;
  for I := 0 to High(ALeft) do
  begin
    while (J < Length(ARight)) and (ARight[J] < ALeft[I] - ATolFrames) do
      Inc(J);
    if (J < Length(ARight)) and (Abs(ALeft[I] - ARight[J]) <= ATolFrames) then
    begin
      Inc(Result);
      Inc(J);
    end;
  end;
end;

function FormatOnsetTimesSec(const AFrames: TInt64Frames; const ASampleRate: Integer;
  const AMaxItems: Integer = 24): String;
var
  I, LLim: Integer;
  LFS: TFormatSettings;
begin
  Result := '';
  if (Length(AFrames) = 0) or (ASampleRate <= 0) then Exit;
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  LLim := Min(Length(AFrames), AMaxItems);
  for I := 0 to LLim - 1 do
  begin
    if I > 0 then Result := Result + ' ';
    Result := Result + Format('%.2f', [AFrames[I] / ASampleRate], LFS);
  end;
  if Length(AFrames) > LLim then
    Result := Result + Format(' ...(+%d)', [Length(AFrames) - LLim]);
end;

function CompareDecisionJournalStreams(
  const ALeftPlan, ALeftPlayed, ARightPlan, ARightPlayed: TStream;
  const ALeftLabel, ARightLabel: String;
  const ASampleRate: Integer;
  const AWindowSeconds: Double;
  const AToleranceMs: Double): TJournalRevisionOnsetComparison;
var
  LLPlan, LLPlay, LRPlan, LRPlay: TPartOnsetFrames;
  LWinFrames, LTolFrames: Int64;
  K: Integer;
begin
  Result := Default(TJournalRevisionOnsetComparison);
  Need(ASampleRate > 0, 'CompareDecisionJournalStreams requires positive sample rate');
  Result.LeftJobId := ALeftLabel;
  Result.RightJobId := ARightLabel;
  Result.SampleRate := ASampleRate;
  Result.WindowSeconds := Max(0.0, AWindowSeconds);
  Result.ToleranceMs := Max(0.0, AToleranceMs);
  LWinFrames := Round(Result.WindowSeconds * ASampleRate);
  LTolFrames := Round((Result.ToleranceMs / 1000.0) * ASampleRate);

  ExtractJournalAttackFrames(ALeftPlan, LLPlan);
  ExtractJournalAttackFrames(ALeftPlayed, LLPlay);
  ExtractJournalAttackFrames(ARightPlan, LRPlan);
  ExtractJournalAttackFrames(ARightPlayed, LRPlay);

  for K := 0 to 5 do
  begin
    Result.Parts[K].PartIndex := K;
    Result.Parts[K].PartName := CJournalPartNames[K];
    Result.Parts[K].LeftPlanWindow := CountOnsetsInWindow(LLPlan[K], LWinFrames);
    Result.Parts[K].LeftPlayedWindow := CountOnsetsInWindow(LLPlay[K], LWinFrames);
    Result.Parts[K].LeftPlanWhole := Length(LLPlan[K]);
    Result.Parts[K].LeftPlayedWhole := Length(LLPlay[K]);
    Result.Parts[K].LeftPlanVsPlayedMatched := CountMatchedOnsets(LLPlan[K], LLPlay[K], LTolFrames);

    Result.Parts[K].RightPlanWindow := CountOnsetsInWindow(LRPlan[K], LWinFrames);
    Result.Parts[K].RightPlayedWindow := CountOnsetsInWindow(LRPlay[K], LWinFrames);
    Result.Parts[K].RightPlanWhole := Length(LRPlan[K]);
    Result.Parts[K].RightPlayedWhole := Length(LRPlay[K]);
    Result.Parts[K].RightPlanVsPlayedMatched := CountMatchedOnsets(LRPlan[K], LRPlay[K], LTolFrames);

    Result.Parts[K].LeftVsRightPlayedMatched := CountMatchedOnsets(LLPlay[K], LRPlay[K], LTolFrames);
    Result.Parts[K].LeftPlayedTimesSec := FormatOnsetTimesSec(LLPlay[K], ASampleRate);
    Result.Parts[K].RightPlayedTimesSec := FormatOnsetTimesSec(LRPlay[K], ASampleRate);
  end;
  Result.Valid := True;
  Result.Summary := Format(
    'Snare plan %d->%d | played %d->%d (0..%.0fs: %d->%d) | Bass played %d->%d (0..%.0fs: %d->%d)',
    [Result.Parts[4].LeftPlanWhole, Result.Parts[4].RightPlanWhole,
     Result.Parts[4].LeftPlayedWhole, Result.Parts[4].RightPlayedWhole,
     Result.WindowSeconds, Result.Parts[4].LeftPlayedWindow, Result.Parts[4].RightPlayedWindow,
     Result.Parts[0].LeftPlayedWhole, Result.Parts[0].RightPlayedWhole,
     Result.WindowSeconds, Result.Parts[0].LeftPlayedWindow, Result.Parts[0].RightPlayedWindow]);
end;

function CompareStudioJobOnsets(
  const ALeftCatalog, ALeftJobId, ARightCatalog, ARightJobId: String;
  const AWindowSeconds: Double;
  const AToleranceMs: Double): TJournalRevisionOnsetComparison;
var
  LLRes, LRRes, LWrap: TJSONObject;
  LLPlanSt, LLPlaySt, LRPlanSt, LRPlaySt: TStream;
  LPath: String;
  LSr: Integer;

  function LoadResultObj(const ACat, AId: String): TJSONObject;
  begin
    Result := nil;
    LPath := StudioJobDirectory(ACat, AId) + PathDelim + 'result.json';
    if FileExists(LPath) then
      Exit(ReadStudioJSON(LPath));
    LWrap := ReadStudioJob(ACat, AId);
    try
      if (LWrap <> nil) and (LWrap.Find('results') is TJSONObject) then
        Result := TJSONObject(LWrap.Objects['results'].Clone);
    finally
      LWrap.Free;
    end;
  end;

  function OpenJournalIfPresent(const ACat: String; const ARes: TJSONObject;
    const AKey: String): TStream;
  begin
    Result := nil;
    if (ARes <> nil) and (ARes.Find(AKey) is TJSONObject) then
      Result := OpenStudioDecisionJournal(ACat, ARes.Objects[AKey]);
  end;

begin
  LLRes := nil; LRRes := nil;
  LLPlanSt := nil; LLPlaySt := nil; LRPlanSt := nil; LRPlaySt := nil;
  try
    LLRes := LoadResultObj(ALeftCatalog, ALeftJobId);
    LRRes := LoadResultObj(ARightCatalog, ARightJobId);
    Need((LLRes <> nil) and (LRRes <> nil), 'Both jobs require completed results to compare decision journals');
    LSr := 48000;
    if (LLRes.Find('settings') is TJSONObject) then
      LSr := LLRes.Objects['settings'].Get('sample_rate', 48000);
    if LSr <= 0 then LSr := 48000;
    LLPlanSt := OpenJournalIfPresent(ALeftCatalog, LLRes, 'decisions');
    LLPlaySt := OpenJournalIfPresent(ALeftCatalog, LLRes, 'performed_decisions');
    LRPlanSt := OpenJournalIfPresent(ARightCatalog, LRRes, 'decisions');
    LRPlaySt := OpenJournalIfPresent(ARightCatalog, LRRes, 'performed_decisions');
    Need((LLPlaySt <> nil) and (LRPlaySt <> nil),
      'Both jobs require persisted performed_decisions journals');
    Result := CompareDecisionJournalStreams(
      LLPlanSt, LLPlaySt, LRPlanSt, LRPlaySt,
      ALeftJobId, ARightJobId, LSr, AWindowSeconds, AToleranceMs);
  finally
    LRPlaySt.Free;
    LRPlanSt.Free;
    LLPlaySt.Free;
    LLPlanSt.Free;
    LRRes.Free;
    LLRes.Free;
  end;
end;

function EncodeJournalOnsetComparisonJSON(const AComp: TJournalRevisionOnsetComparison): TJSONObject;
var
  LArr: TJSONArray;
  LRow: TJSONObject;
  K: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.journal.onsets.v1');
  Result.Add('valid', AComp.Valid);
  Result.Add('left_job_id', AComp.LeftJobId);
  Result.Add('right_job_id', AComp.RightJobId);
  Result.Add('sample_rate', AComp.SampleRate);
  Result.Add('window_seconds', AComp.WindowSeconds);
  Result.Add('tolerance_ms', AComp.ToleranceMs);
  Result.Add('summary', AComp.Summary);
  LArr := TJSONArray.Create;
  for K := 0 to 5 do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('part_index', AComp.Parts[K].PartIndex);
    LRow.Add('part', AComp.Parts[K].PartName);
    LRow.Add('left_plan_window', AComp.Parts[K].LeftPlanWindow);
    LRow.Add('left_played_window', AComp.Parts[K].LeftPlayedWindow);
    LRow.Add('left_plan_whole', AComp.Parts[K].LeftPlanWhole);
    LRow.Add('left_played_whole', AComp.Parts[K].LeftPlayedWhole);
    LRow.Add('left_plan_vs_played_matched', AComp.Parts[K].LeftPlanVsPlayedMatched);
    LRow.Add('right_plan_window', AComp.Parts[K].RightPlanWindow);
    LRow.Add('right_played_window', AComp.Parts[K].RightPlayedWindow);
    LRow.Add('right_plan_whole', AComp.Parts[K].RightPlanWhole);
    LRow.Add('right_played_whole', AComp.Parts[K].RightPlayedWhole);
    LRow.Add('right_plan_vs_played_matched', AComp.Parts[K].RightPlanVsPlayedMatched);
    LRow.Add('left_vs_right_played_matched', AComp.Parts[K].LeftVsRightPlayedMatched);
    LRow.Add('left_played_times_sec', AComp.Parts[K].LeftPlayedTimesSec);
    LRow.Add('right_played_times_sec', AComp.Parts[K].RightPlayedTimesSec);
    LArr.Add(LRow);
  end;
  Result.Add('parts', LArr);
end;

function FormatJournalOnsetComparisonText(const AComp: TJournalRevisionOnsetComparison): String;
var
  LSb: TStringList;
  K: Integer;
begin
  LSb := TStringList.Create;
  try
    LSb.Add(Format('Journal Onset Correspondence: %s vs %s (window=0..%.1fs, tol=%.0fms)',
      [AComp.LeftJobId, AComp.RightJobId, AComp.WindowSeconds, AComp.ToleranceMs]));
    LSb.Add('Summary: ' + AComp.Summary);
    LSb.Add('Part      | LPlan(win/all) | LPlay(win/all) | RPlan(win/all) | RPlay(win/all) | Match(L/R/LR)');
    for K := 0 to 5 do
      with AComp.Parts[K] do
        LSb.Add(Format('%-9s | %5d / %5d  | %5d / %5d  | %5d / %5d  | %5d / %5d  | %3d / %3d / %3d',
          [PartName, LeftPlanWindow, LeftPlanWhole, LeftPlayedWindow, LeftPlayedWhole,
           RightPlanWindow, RightPlanWhole, RightPlayedWindow, RightPlayedWhole,
           LeftPlanVsPlayedMatched, RightPlanVsPlayedMatched, LeftVsRightPlayedMatched]));
    LSb.Add('Left snare played (s):  ' + AComp.Parts[4].LeftPlayedTimesSec);
    LSb.Add('Right snare played (s): ' + AComp.Parts[4].RightPlayedTimesSec);
    Result := LSb.Text;
  finally
    LSb.Free;
  end;
end;

function ReadRawAudioBytesFile(const APath: String): TAudioBytes;
var
  LFs: TFileStream;
begin
  Result := nil;
  Need(FileExists(APath), 'Style candidate file missing: ' + APath);
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, LFs.Size);
    if LFs.Size > 0 then
      LFs.ReadBuffer(Result[0], LFs.Size);
  finally
    LFs.Free;
  end;
end;

function Sha256AudioBytes(const ABytes: TAudioBytes): String;
var
  LMs: TMemoryStream;
begin
  LMs := TMemoryStream.Create;
  try
    if Length(ABytes) > 0 then
      LMs.WriteBuffer(ABytes[0], Length(ABytes));
    LMs.Position := 0;
    Result := Sha256Stream(LMs, LMs.Size);
  finally
    LMs.Free;
  end;
end;

function Sha256String(const AStr: String): String;
var
  LMs: TMemoryStream;
  LRaw: RawByteString;
begin
  LRaw := RawByteString(AStr);
  LMs := TMemoryStream.Create;
  try
    if Length(LRaw) > 0 then
      LMs.WriteBuffer(LRaw[1], Length(LRaw));
    LMs.Position := 0;
    Result := Sha256Stream(LMs, LMs.Size);
  finally
    LMs.Free;
  end;
end;

function BytesToUtf8String(const ABytes: TAudioBytes): String;
var
  LRaw: RawByteString;
begin
  if Length(ABytes) = 0 then Exit('');
  SetLength(LRaw, Length(ABytes));
  Move(ABytes[0], LRaw[1], Length(ABytes));
  Result := String(LRaw);
end;

function HashCanonicalProviders(const ADef: TSemanticStyleDefinition): String;
var
  SL: TStringList;
  I, J, K: Integer;
  LAllow: String;
begin
  SL := TStringList.Create;
  try
    SL.Add('providers=' + IntToStr(Length(ADef.Providers)));
    for I := 0 to High(ADef.Providers) do
    begin
      SL.Add(Format('p%d.nm=%s;role=%s;key=%s;pal=%s;dom=%s;tpq=%d;pol=%s;voc=%s;anc=%s',
        [I, ADef.Providers[I].Contract.Name, ADef.Providers[I].Contract.RoleId,
         ADef.Providers[I].Contract.KeyReference, ADef.Providers[I].Contract.PaletteIdentity,
         ADef.Providers[I].Contract.MusicalDomain, ADef.Providers[I].Contract.TicksPerQuarter,
         ADef.Providers[I].ExtractionPolicy, ADef.Providers[I].VocabularySha256,
         ADef.Providers[I].VocabularyAncestor]));
      SL.Add('p' + IntToStr(I) + '.model=' + Sha256String(ADef.Providers[I].ModelText));
      SL.Add(Format('p%d.pref=%d;con=%d;sc=%d',
        [I, Length(ADef.Providers[I].Preferences),
         Length(ADef.Providers[I].Constraints), Length(ADef.Providers[I].Scopes)]));
      for J := 0 to High(ADef.Providers[I].Preferences) do
        SL.Add(Format('p%d.pr%d=%s:%d',
          [I, J, ADef.Providers[I].Preferences[J].Token,
           ADef.Providers[I].Preferences[J].Multiplier]));
      for J := 0 to High(ADef.Providers[I].Constraints) do
      begin
        LAllow := '';
        for K := 0 to High(ADef.Providers[I].Constraints[J].AllowedTokens) do
        begin
          if K > 0 then LAllow := LAllow + ',';
          LAllow := LAllow + ADef.Providers[I].Constraints[J].AllowedTokens[K];
        end;
        SL.Add(Format('p%d.cn%d=%d:%s',
          [I, J, ADef.Providers[I].Constraints[J].Position, LAllow]));
      end;
    end;
    Result := Sha256String(SL.Text);
  finally
    SL.Free;
  end;
end;

function HashCanonicalRuns(const ADef: TSemanticStyleDefinition): String;
var
  SL: TStringList;
  I, J, K: Integer;
  LToks: String;
begin
  SL := TStringList.Create;
  try
    SL.Add('runs=' + IntToStr(Length(ADef.Runs)));
    for I := 0 to High(ADef.Runs) do
    begin
      SL.Add(Format('r%d.src=%d;pol=%s;s=%d;e=%d;gap=%d;tpq=%d;cs=%d;cr=%d',
        [I, ADef.Runs[I].SourceIndex, ADef.Runs[I].ProposalPolicy,
         ADef.Runs[I].StartFrame, ADef.Runs[I].EndFrame, ADef.Runs[I].GapBeforeFrames,
         ADef.Runs[I].TicksPerQuarter, ADef.Runs[I].ClockStartTick,
         Ord(ADef.Runs[I].ClockRounding)]));
      SL.Add(Format('r%d.tc=%d;tg=%d;tk=%d;wt=%d',
        [I, Length(ADef.Runs[I].TempoChanges), Length(ADef.Runs[I].TimeGrids),
         Length(ADef.Runs[I].Tokens), Length(ADef.Runs[I].Weights)]));
      for J := 0 to High(ADef.Runs[I].Weights) do
        SL.Add(Format('r%d.w%d=%d', [I, J, ADef.Runs[I].Weights[J]]));
      for J := 0 to High(ADef.Runs[I].Tokens) do
      begin
        LToks := '';
        for K := 0 to High(ADef.Runs[I].Tokens[J]) do
        begin
          if K > 0 then LToks := LToks + ',';
          LToks := LToks + ADef.Runs[I].Tokens[J][K];
        end;
        SL.Add(Format('r%d.t%d=%s', [I, J, Sha256String(LToks)]));
      end;
    end;
    Result := Sha256String(SL.Text);
  finally
    SL.Free;
  end;
end;

function HashCanonicalSourceGeometry(const ADef: TSemanticStyleDefinition): String;
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add('sources=' + IntToStr(Length(ADef.Sources)));
    for I := 0 to High(ADef.Sources) do
      SL.Add(Format('s%d.sha=%s;grp=%s;spl=%d;sr=%d;fc=%d;osha=%s;osr=%d;ofc=%d;os=%d;oe=%d',
        [I, ADef.Sources[I].Sha256, ADef.Sources[I].GroupId, Ord(ADef.Sources[I].Split),
         ADef.Sources[I].SampleRate, ADef.Sources[I].FrameCount,
         ADef.Sources[I].OriginSha256, ADef.Sources[I].OriginSampleRate,
         ADef.Sources[I].OriginFrameCount, ADef.Sources[I].OriginStartFrame,
         ADef.Sources[I].OriginEndFrame]));
    Result := Sha256String(SL.Text);
  finally
    SL.Free;
  end;
end;

function HashCanonicalSoundsAndRecipe(const ADef: TSemanticStyleDefinition): String;
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add(Format('layout.nv=%s;hm=%d;vr=%d;vp=%d;pr=%d;sn=%d',
      [BoolToStr(ADef.NamedVoices, True), Ord(ADef.HarmonyMode),
       Length(ADef.VoiceRanges), Length(ADef.VoicePairs),
       Length(ADef.Projections), Length(ADef.Sounds)]));
    for I := 0 to High(ADef.VoiceRanges) do
      SL.Add(Format('vr%d=%d..%d', [I, ADef.VoiceRanges[I].MinimumPitch, ADef.VoiceRanges[I].MaximumPitch]));
    for I := 0 to High(ADef.Sounds) do
      SL.Add(Format('sn%d=%s:%s:%s',
        [I, ADef.Sounds[I].RoleId,
         Sha256AudioBytes(ADef.Sounds[I].Timbre),
         Sha256AudioBytes(ADef.Sounds[I].Envelope)]));
    SL.Add(Format('inst.en=%s;sr=%d;ic=%d;pc=%d;ex=%d',
      [BoolToStr(ADef.Instrumental.Enabled, True), ADef.Instrumental.SampleRate,
       Length(ADef.Instrumental.Instruments), Length(ADef.Instrumental.Percussion),
       Length(ADef.Instrumental.Expression)]));
    for I := 0 to High(ADef.Instrumental.Instruments) do
      SL.Add(Format('in%d=%s:%d', [I, String(ADef.Instrumental.Instruments[I].Id),
        Length(ADef.Instrumental.Instruments[I].Zones)]));
    Result := Sha256String(SL.Text);
  finally
    SL.Free;
  end;
end;

function DescribePrepEvidenceDiff(const ALeftBytes, ARightBytes: TAudioBytes): String;
var
  LD1, LD2: TJSONData;
  LO1, LO2, LC1, LC2, LR1, LR2: TJSONObject;
  LP: TStringList;
  LRev1, LRev2: Integer;
  LClip1, LClip2: String;
begin
  Result := '';
  LD1 := nil; LD2 := nil;
  LP := TStringList.Create;
  try
    try
      LD1 := ParseNativeJSON(BytesToUtf8String(ALeftBytes));
      LD2 := ParseNativeJSON(BytesToUtf8String(ARightBytes));
      if (LD1 is TJSONObject) and (LD2 is TJSONObject) then
      begin
        LO1 := TJSONObject(LD1);
        LO2 := TJSONObject(LD2);
        if (LO1.Find('clip_receipt') is TJSONObject) and (LO2.Find('clip_receipt') is TJSONObject) then
        begin
          LC1 := LO1.Objects['clip_receipt'];
          LC2 := LO2.Objects['clip_receipt'];
          LClip1 := Trim(LC1.Get('clip_id', ''));
          LClip2 := Trim(LC2.Get('clip_id', ''));
          if (LC1.Find('recipe') is TJSONObject) and (LC2.Find('recipe') is TJSONObject) then
          begin
            LR1 := LC1.Objects['recipe'];
            LR2 := LC2.Objects['recipe'];
            LRev1 := LR1.Get('discovery_revision', -1);
            LRev2 := LR2.Get('discovery_revision', -1);
            if LRev1 <> LRev2 then
              LP.Add(Format('clip_receipt.recipe.discovery_revision: %d vs %d', [LRev1, LRev2]));
          end;
          if LClip1 <> LClip2 then
            LP.Add(Format('clip_receipt.clip_id: %s vs %s', [Copy(LClip1, 1, 12), Copy(LClip2, 1, 12)]));
        end;
      end;
    except
      { Non-JSON preparation evidence: fall back to raw hash note }
    end;
    LP.Delimiter := ';';
    LP.StrictDelimiter := True;
    Result := StringReplace(LP.DelimitedText, ';', '; ', [rfReplaceAll]);
  finally
    LP.Free;
    LD2.Free;
    LD1.Free;
  end;
end;

function CompareStyleCandidateBytes(const ALeftBytes, ARightBytes: TAudioBytes;
  const ALeftLabel, ARightLabel: String): TStyleCandidateDiffReport;
var
  LStyleL, LStyleR: TSemanticStyle;
  LDefL, LDefR: TSemanticStyleDefinition;
  LMinLen, I: Int64;
  LHProvL, LHProvR, LHRunL, LHRunR, LHSrcL, LHSrcR, LHSndL, LHSndR: String;
  LProvNotes: TStringList;
  LIdx: Integer;
  LPrepDiff: String;
begin
  Result := Default(TStyleCandidateDiffReport);
  Result.LeftPath := ALeftLabel;
  Result.RightPath := ARightLabel;
  Result.LeftBytes := Length(ALeftBytes);
  Result.RightBytes := Length(ARightBytes);
  Result.LeftRawSha256 := Sha256AudioBytes(ALeftBytes);
  Result.RightRawSha256 := Sha256AudioBytes(ARightBytes);
  Result.RawEqual := SameText(Result.LeftRawSha256, Result.RightRawSha256);

  Result.FirstDiffByteOffset := -1;
  LMinLen := Min(Length(ALeftBytes), Length(ARightBytes));
  for I := 0 to LMinLen - 1 do
    if ALeftBytes[I] <> ARightBytes[I] then
    begin
      Result.FirstDiffByteOffset := I;
      Break;
    end;
  if (Result.FirstDiffByteOffset < 0) and (Length(ALeftBytes) <> Length(ARightBytes)) then
    Result.FirstDiffByteOffset := LMinLen;

  LStyleL := nil;
  LStyleR := nil;
  LProvNotes := TStringList.Create;
  try
    LStyleL := DecodeSemanticStyle(ALeftBytes);
    LStyleR := DecodeSemanticStyle(ARightBytes);
    LDefL := LStyleL.CopyDefinition;
    LDefR := LStyleR.CopyDefinition;

    Result.LeftCorpusRevision := LDefL.Corpus.RevisionIdentity;
    Result.RightCorpusRevision := LDefR.Corpus.RevisionIdentity;

    LHProvL := HashCanonicalProviders(LDefL);
    LHProvR := HashCanonicalProviders(LDefR);
    LHRunL := HashCanonicalRuns(LDefL);
    LHRunR := HashCanonicalRuns(LDefR);
    LHSrcL := HashCanonicalSourceGeometry(LDefL);
    LHSrcR := HashCanonicalSourceGeometry(LDefR);
    LHSndL := HashCanonicalSoundsAndRecipe(LDefL);
    LHSndR := HashCanonicalSoundsAndRecipe(LDefR);

    Result.LeftMusicalSha256 := Sha256String(LHProvL + '|' + LHRunL + '|' + LHSrcL + '|' + LHSndL);
    Result.RightMusicalSha256 := Sha256String(LHProvR + '|' + LHRunR + '|' + LHSrcR + '|' + LHSndR);
    Result.MusicalPayloadEqual := SameText(Result.LeftMusicalSha256, Result.RightMusicalSha256);
    Result.Valid := True;

    { Inspect provenance metadata differences independently }
    for LIdx := 0 to Min(High(LDefL.Sources), High(LDefR.Sources)) do
    begin
      if LDefL.Sources[LIdx].OriginMetadataIdentity <> LDefR.Sources[LIdx].OriginMetadataIdentity then
        LProvNotes.Add(Format('sources[%d].origin_metadata_identity: %s vs %s',
          [LIdx, Copy(LDefL.Sources[LIdx].OriginMetadataIdentity, 1, 12),
           Copy(LDefR.Sources[LIdx].OriginMetadataIdentity, 1, 12)]));
      if LDefL.Sources[LIdx].PreparationSha256 <> LDefR.Sources[LIdx].PreparationSha256 then
      begin
        LPrepDiff := DescribePrepEvidenceDiff(LDefL.Sources[LIdx].PreparationEvidence,
          LDefR.Sources[LIdx].PreparationEvidence);
        if LPrepDiff <> '' then
          LProvNotes.Add(Format('sources[%d].preparation_evidence(%s)', [LIdx, LPrepDiff]))
        else
          LProvNotes.Add(Format('sources[%d].preparation_sha256: %s vs %s',
            [LIdx, Copy(LDefL.Sources[LIdx].PreparationSha256, 1, 12),
             Copy(LDefR.Sources[LIdx].PreparationSha256, 1, 12)]));
      end;
    end;
    if Result.LeftCorpusRevision <> Result.RightCorpusRevision then
      LProvNotes.Add(Format('corpus.revision_identity: %s vs %s',
        [Copy(Result.LeftCorpusRevision, 1, 12), Copy(Result.RightCorpusRevision, 1, 12)]));
    LProvNotes.Delimiter := ';';
    LProvNotes.StrictDelimiter := True;
    Result.ProvenanceDiffs := StringReplace(LProvNotes.DelimitedText, ';', '; ', [rfReplaceAll]);

    if Result.RawEqual then
    begin
      Result.DiffScope := 'none';
      Result.FirstDiffField := 'none';
      Result.Summary := 'IDENTICAL .pysg artifacts (raw and decoded musical payload match 100%)';
    end
    else if not Result.MusicalPayloadEqual then
    begin
      Result.DiffScope := 'musical_payload';
      if LHSrcL <> LHSrcR then Result.FirstDiffField := 'sources.audio_identity_or_geometry'
      else if LHProvL <> LHProvR then Result.FirstDiffField := 'providers.models_or_constraints'
      else if LHRunL <> LHRunR then Result.FirstDiffField := 'runs.tokens_or_weights'
      else Result.FirstDiffField := 'sounds_or_instrumental_recipe';
      Result.Summary := Format(
        'MUSICAL PAYLOAD DIFFERS at %s (first_byte=%d, musical_sha %s vs %s)',
        [Result.FirstDiffField, Result.FirstDiffByteOffset,
         Copy(Result.LeftMusicalSha256, 1, 12), Copy(Result.RightMusicalSha256, 1, 12)]);
    end
    else
    begin
      Result.DiffScope := 'provenance_only';
      if LProvNotes.Count > 0 then
        Result.FirstDiffField := LProvNotes[0]
      else
        Result.FirstDiffField := 'archive_wrapper_metadata';
      Result.Summary := Format(
        'PROVENANCE-ONLY DIFF: musical payload 100%% identical (%s); raw .pysg diverges at byte %d (%s)',
        [Copy(Result.LeftMusicalSha256, 1, 12), Result.FirstDiffByteOffset, Result.FirstDiffField]);
    end;
  finally
    LProvNotes.Free;
    LStyleR.Free;
    LStyleL.Free;
  end;
end;

function CompareStyleCandidateFiles(const ALeftPath, ARightPath: String): TStyleCandidateDiffReport;
var
  LB1, LB2: TAudioBytes;
begin
  LB1 := ReadRawAudioBytesFile(ALeftPath);
  LB2 := ReadRawAudioBytesFile(ARightPath);
  Result := CompareStyleCandidateBytes(LB1, LB2, ALeftPath, ARightPath);
end;

function EncodeStyleCandidateDiffJSON(const ARep: TStyleCandidateDiffReport): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.style_candidate.diff.v1');
  Result.Add('valid', ARep.Valid);
  Result.Add('left_bytes', ARep.LeftBytes);
  Result.Add('right_bytes', ARep.RightBytes);
  Result.Add('left_raw_sha256', ARep.LeftRawSha256);
  Result.Add('right_raw_sha256', ARep.RightRawSha256);
  Result.Add('left_musical_sha256', ARep.LeftMusicalSha256);
  Result.Add('right_musical_sha256', ARep.RightMusicalSha256);
  Result.Add('left_corpus_revision', ARep.LeftCorpusRevision);
  Result.Add('right_corpus_revision', ARep.RightCorpusRevision);
  Result.Add('raw_equal', ARep.RawEqual);
  Result.Add('musical_payload_equal', ARep.MusicalPayloadEqual);
  Result.Add('first_diff_byte_offset', ARep.FirstDiffByteOffset);
  Result.Add('diff_scope', ARep.DiffScope);
  Result.Add('first_diff_field', ARep.FirstDiffField);
  Result.Add('provenance_diffs', ARep.ProvenanceDiffs);
  Result.Add('summary', ARep.Summary);
end;

function FormatStyleCandidateDiffText(const ARep: TStyleCandidateDiffReport): String;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Add('Style Candidate (.pysg) Diff: ' + ARep.Summary);
    SL.Add(Format('  Bytes:             left=%d  right=%d  first_diff_byte=%d',
      [ARep.LeftBytes, ARep.RightBytes, ARep.FirstDiffByteOffset]));
    SL.Add('  Raw SHA-256:       left=' + ARep.LeftRawSha256);
    SL.Add('                     right=' + ARep.RightRawSha256);
    SL.Add('  Musical SHA-256:   left=' + ARep.LeftMusicalSha256);
    SL.Add('                     right=' + ARep.RightMusicalSha256);
    SL.Add('  Corpus Revision:   left=' + ARep.LeftCorpusRevision);
    SL.Add('                     right=' + ARep.RightCorpusRevision);
    SL.Add('  Diff Scope:        ' + ARep.DiffScope);
    SL.Add('  First Diff Field:  ' + ARep.FirstDiffField);
    if ARep.ProvenanceDiffs <> '' then
      SL.Add('  Provenance Diffs:  ' + ARep.ProvenanceDiffs);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

end.
