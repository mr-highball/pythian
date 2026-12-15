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
  fpjson;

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

function StylePairDiffKindKey(const AKind: TStylePairDiffKind): String;

{ Strictly read-only canonical comparison of two Studio instrumental takes.
  Separates requested treatment (evolution_steps), requested controls,
  effective runtime controls, unknown/unrecorded defaults, and results
  (plan/material/decision/WAV hashes). Ignores incidental job/project IDs and
  object key ordering. Raises EAudio on malformed or incomplete take identities. }
function CompareStudioStyleTakeJSON(
  const ALeftReq, ALeftRes, ALeftStream,
  ARightReq, ARightRes, ARightStream: TJSONObject): TStylePairComparison;

{ Read-only convenience loader reading request.json, result.json and optional
  instrumental-stream-completed.json directly from two saved Studio job folders.
  Never creates, edits, rates, retrains or touches either job directory. }
function CompareStudioStyleTakeJobs(const ACatalogRoot, ALeftJobId,
  ARightJobId: String): TStylePairComparison;

function EncodeStylePairComparisonJSON(const AComp: TStylePairComparison): TJSONObject;
function FormatStylePairComparisonText(const AComp: TStylePairComparison): String;

implementation

uses
  Classes,
  Math,
  SysUtils,
  pythian.audio,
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

function CompareStudioStyleTakeJSON(
  const ALeftReq, ALeftRes, ALeftStream,
  ARightReq, ARightRes, ARightStream: TJSONObject): TStylePairComparison;
var
  LLInst, LRInst, LLMg, LRMg, LLStyle, LRStyle: TJSONObject;
  LLSet, LRSet: TJSONObject;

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

begin
  Result := Default(TStylePairComparison);
  Result.TreatmentName := 'evolution_steps';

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

  { 1. Treatment axis: requested & effective evolution_steps }
  CompareControl('requested.evolution_steps', 'treatment',
    GetFieldVal(LLMg, 'evolution_steps'), GetFieldVal(LRMg, 'evolution_steps'), True, False);
  CompareControl('effective.evolution_steps', 'treatment',
    GetEffectiveEvoSteps(ALeftRes, ALeftStream),
    GetEffectiveEvoSteps(ARightRes, ARightStream), True, False);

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
  CompareControl('requested.seeds', 'control',
    GetFieldVal(ALeftReq, 'seeds'), GetFieldVal(ARightReq, 'seeds'));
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
  CompareControl('requested.physical_strings', 'renderer',
    GetFieldVal(LLMg, 'physical_strings'), GetFieldVal(LRMg, 'physical_strings'));
  CompareControl('effective.physical_strings', 'renderer',
    GetEffectivePhysicalSummary(ALeftRes, 'strings_enabled'),
    GetEffectivePhysicalSummary(ARightRes, 'strings_enabled'));

  CompareControl('requested.physical_drums', 'renderer',
    NormalizePhysicalDrumsVal(LLMg), NormalizePhysicalDrumsVal(LRMg));
  CompareControl('effective.physical_drums', 'renderer',
    GetEffectivePhysicalSummary(ALeftRes, 'drums'),
    GetEffectivePhysicalSummary(ARightRes, 'drums'));

  CompareControl('requested.physical_quality', 'renderer',
    NormalizePhysicalQualityVal(LLMg), NormalizePhysicalQualityVal(LRMg));
  CompareControl('effective.physical_quality', 'renderer',
    GetEffectivePhysicalSummary(ALeftRes, 'quality'),
    GetEffectivePhysicalSummary(ARightRes, 'quality'));

  { 6. Multi-graph & isolation overrides (surface unknown defaults honestly when unlogged) }
  CompareControl('requested.percussion_kit', 'control',
    GetFieldVal(LLMg, 'percussion_kit'), GetFieldVal(LRMg, 'percussion_kit'));
  CompareControl('requested.orchestration_mode', 'control',
    GetFieldVal(LLMg, 'orchestration_mode'), GetFieldVal(LRMg, 'orchestration_mode'));
  CompareControl('requested.aux_percussion', 'control',
    GetFieldVal(LLMg, 'aux_percussion'), GetFieldVal(LRMg, 'aux_percussion'));
  CompareControl('requested.drum_rig', 'renderer',
    GetFieldVal(LLMg, 'drum_rig'), GetFieldVal(LRMg, 'drum_rig'));
  CompareControl('requested.tone_rigs', 'renderer',
    GetFieldVal(LLInst, 'tone_rigs'), GetFieldVal(LRInst, 'tone_rigs'));
  CompareControl('requested.adaptive_timbre_enabled', 'control',
    GetFieldVal(LLMg, 'adaptive_timbre_enabled'), GetFieldVal(LRMg, 'adaptive_timbre_enabled'));
  CompareControl('requested.adaptive_timbre_pct', 'control',
    GetFieldVal(LLMg, 'adaptive_timbre_pct'), GetFieldVal(LRMg, 'adaptive_timbre_pct'));
  CompareControl('requested.directions', 'control',
    GetFieldVal(LLMg, 'directions'), GetFieldVal(LRMg, 'directions'));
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
  CompareControl('effective.match_phrase_backing', 'control',
    GetIsolationField(ALeftStream, 'match_phrase_backing'),
    GetIsolationField(ARightStream, 'match_phrase_backing'));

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
  Result.IsCleanTreatmentPair := Result.ControlsMatch and (Result.TreatmentDiffCount > 0);

  if Result.IsCleanTreatmentPair then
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

function CompareStudioStyleTakeJobs(const ACatalogRoot, ALeftJobId,
  ARightJobId: String): TStylePairComparison;
var
  LLDir, LRDir, LPath: String;
  LLReq, LLRes, LLStr, LRReq, LRRes, LRStr: TJSONObject;
begin
  LLDir := StudioJobDirectory(ACatalogRoot, ALeftJobId);
  LRDir := StudioJobDirectory(ACatalogRoot, ARightJobId);
  LLReq := nil; LLRes := nil; LLStr := nil;
  LRReq := nil; LRRes := nil; LRStr := nil;
  try
    LPath := LLDir + PathDelim + 'request.json';
    Need(FileExists(LPath), 'Left job request.json not found');
    LLReq := ReadStudioJSON(LPath);
    LPath := LLDir + PathDelim + 'result.json';
    if FileExists(LPath) then LLRes := ReadStudioJSON(LPath);
    LPath := LLDir + PathDelim + 'instrumental-stream-completed.json';
    if FileExists(LPath) then LLStr := ReadStudioJSON(LPath);

    LPath := LRDir + PathDelim + 'request.json';
    Need(FileExists(LPath), 'Right job request.json not found');
    LRReq := ReadStudioJSON(LPath);
    LPath := LRDir + PathDelim + 'result.json';
    if FileExists(LPath) then LRRes := ReadStudioJSON(LPath);
    LPath := LRDir + PathDelim + 'instrumental-stream-completed.json';
    if FileExists(LPath) then LRStr := ReadStudioJSON(LPath);

    Result := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
  finally
    LRStr.Free;
    LRRes.Free;
    LRReq.Free;
    LLStr.Free;
    LLRes.Free;
    LLReq.Free;
  end;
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

end.
