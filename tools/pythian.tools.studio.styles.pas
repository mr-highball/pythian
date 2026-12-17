(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.styles;

{$mode delphi}{$H+}

interface

uses fpjson, pythian.audio, pythian.progress;

const
  { Native storage envelope, independent of the semantic decoder's own tighter
    versioned limits. Catalog listing/admission must remain WFC-free. }
  MaximumStudioStyleBytes = 64 * 1024 * 1024;

{ Private immutable model artifacts and named references. Listing reads only
  bounded metadata. Saving a name never learns, generates or copies source PCM. }
procedure RetainStudioStyleBytes(const ACatalogRoot, ASha256: String;
  const ABytes: TAudioBytes; const AProgress: TWorkProgressCallback = nil);
function ReadStudioStyleBytes(const ACatalogRoot, ASha256: String;
  const AProgress: TWorkProgressCallback = nil): TAudioBytes;
function ReadStudioNamedStyle(const ACatalogRoot, AId: String): TJSONObject;
procedure AddStudioStyleSummary(const ARecord, ARow: TJSONObject);
function ListStudioStyles(const ACatalogRoot: String): TJSONObject;
function SaveStudioStyle(const ACatalogRoot: String; const AWrite: TJSONObject): TJSONObject;
function RenameStudioStyle(const ACatalogRoot: String; const ABody: TJSONObject): TJSONObject;
function DeleteStudioStyle(const ACatalogRoot: String; const ABody: TJSONObject): TJSONObject;

implementation

uses {$IFDEF MSWINDOWS}Windows, {$ENDIF}Classes, SysUtils, DateUtils, Math,
  pythian.text, pythian.hash,
  pythian.music.relationships, pythian.music.behaviors,
  pythian.tools.json, pythian.tools.path,
  pythian.tools.studio.jobs, pythian.tools.listen.assets,
  pythian.tools.studio.instrumental.config;

const
  CFormat = 'pythian.studio.style.v1';
  CMaximumStyles = 128;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then raise EAudio.Create(AMessage);
end;

function IsDigest(const AValue: String): Boolean;
var I: Integer;
begin
  Result := Length(AValue) = 64;
  if not Result then Exit;
  for I := 1 to Length(AValue) do
    if not (AValue[I] in ['0'..'9', 'a'..'f']) then Exit(False);
end;

function ArtifactPath(const ACatalogRoot, ASha256: String): String;
begin
  Need(IsDigest(ASha256), 'Invalid saved style identity');
  Result := ListeningAssetDirectory(ACatalogRoot) + PathDelim + 'styles' +
    PathDelim + ASha256 + '.pysg';
end;

function StyleRoot(const ACatalogRoot: String): String;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) +
    'studio' + PathDelim + 'styles' + PathDelim;
end;

function StyleNowUtcMs: Int64;
{$IFDEF MSWINDOWS}
var
  LFt: TFileTime;
  LTicks: QWord;
begin
  GetSystemTimeAsFileTime(LFt);
  LTicks := (QWord(LFt.dwHighDateTime) shl 32) or QWord(LFt.dwLowDateTime);
  if LTicks > QWord(116444736000000000) then
    Result := Int64((LTicks - QWord(116444736000000000)) div 10000)
  else
    Result := 0;
end;
{$ELSE}
begin
  Result := Int64(DateTimeToUnix(LocalTimeToUniversal(Now), False)) * 1000;
end;
{$ENDIF}

function StyleCreatedAtMs(const ACatalogRoot, AId: String;
  const ARecord: TJSONObject): Int64;
begin
  Result := 0;
  if ARecord <> nil then
    Result := ARecord.Get('created_at_ms', Int64(0));
  if Result <= 0 then
    Result := StudioFileLastWriteUtcMs(StyleRoot(ACatalogRoot) + AId + '.json');
end;

function NameIdentity(const AName: TScalarText; const ASha256: String): String;
var LBinding: TJSONObject;
begin
  LBinding := TJSONObject.Create(['format', CFormat, 'name', NativeJSONText(AName),
    'sha256', ASha256]);
  try Result := 'style-' + HashNativeText(WriteNativeJSON(LBinding, 1024));
  finally LBinding.Free end;
end;

function ReadStudioStyleBytes(const ACatalogRoot, ASha256: String;
  const AProgress: TWorkProgressCallback): TAudioBytes;
var
  LFile: TFileStream;
  LAt, LTake: Integer;
begin
  Result := nil;
  LFile := OpenStudioReadStream(ArtifactPath(ACatalogRoot, ASha256));
  try
    Need((LFile.Size > 0) and (LFile.Size <= MaximumStudioStyleBytes),
      'Saved style exceeds its supported byte limit');
    SetLength(Result, LFile.Size);
    LAt := 0;
    repeat
      ReportWork(AProgress, 'studio_style_read', wuBytes, LAt, LFile.Size);
      LTake := Length(Result) - LAt;
      if LTake > 65536 then LTake := 65536;
      LFile.ReadBuffer(Result[LAt], LTake);
      Inc(LAt, LTake);
    until LAt = Length(Result);
    Need(Sha256Bytes(Result, AProgress) = ASha256,
      'Existing style content differs from its immutable identity');
    ReportWork(AProgress, 'studio_style_read', wuBytes, LAt, LFile.Size);
  finally
    LFile.Free;
  end;
end;

procedure RetainStudioStyleBytes(const ACatalogRoot, ASha256: String;
  const ABytes: TAudioBytes; const AProgress: TWorkProgressCallback);
var LPath: String; LExisting: TAudioBytes;
begin
  LPath := ArtifactPath(ACatalogRoot, ASha256);
  Need((Length(ABytes) > 0) and (Length(ABytes) <= MaximumStudioStyleBytes) and
    (Sha256Bytes(ABytes, AProgress) = ASha256), 'Style bytes differ from their identity');
  if not FileExists(NativeFilePath(LPath)) then
  begin
    try
      WriteStudioBinaryNew(LPath, ABytes, MaximumStudioStyleBytes);
    except
      if not FileExists(NativeFilePath(LPath)) then raise;
      { A concurrent writer may have published the same immutable artifact. }
    end;
  end;
  LExisting := ReadStudioStyleBytes(ACatalogRoot, ASha256, AProgress);
  Need(Length(LExisting) = Length(ABytes), 'Existing style length differs');
end;

procedure ValidateStyleClock(const ARecord: TJSONObject);
var
  LRate: TJSONData;
  LTail: TJSONData;
  LRateInt: Integer;
begin
  LRate := ARecord.Find('sample_rate');
  LTail := ARecord.Find('tail_frames');
  Need((LRate <> nil) and (LTail <> nil) and
    (LRate.JSONType = jtNumber) and (LTail.JSONType = jtNumber),
    'Saved style needs its performed sample clock and sound tail');
  Need((LRate.AsFloat = LRate.AsInt64) and
    IsSupportedStudioInstrumentalRate(LRate.AsInteger),
    'Saved style sound clock is out of range');
  LRateInt := LRate.AsInteger;
  Need((LTail.AsFloat = LTail.AsInt64) and (LTail.AsInt64 >= 0) and
    (LTail.AsInt64 <= Int64(86400) * LRateInt),
    'Saved style sound clock is out of range');
end;

procedure AddPerformedClock(const ARecord, AJob: TJSONObject);
var
  LResult: TJSONObject;
  LResources: TJSONObject;
begin
  Need(AJob.Strings['status'] = 'completed', 'Saved style needs its finished source song');
  LResult := AJob.Objects['results'];
  Need((LResult.Find('style_candidate') <> nil) and
    (LResult.Find('style_candidate').JSONType = jtObject),
    'Saved style source song has no retained model receipt');
  Need((LResult.Objects['style_candidate'].Strings['sha256'] = ARecord.Strings['sha256']) and
    (LResult.Objects['style_candidate'].Strings['status'] = 'ready'),
    'Saved style clock belongs to a different model');
  Need((LResult.Find('output_resources') <> nil) and
    (LResult.Find('output_resources').JSONType = jtObject),
    'Saved style source song has no performed output clock');
  LResources := LResult.Objects['output_resources'];
  Need((LResources.Find('sample_rate') <> nil) and
    (LResources.Find('tail_frames') <> nil), 'Saved style output clock is incomplete');
  ARecord.Add('sample_rate', LResources.Find('sample_rate').Clone);
  ARecord.Add('tail_frames', LResources.Find('tail_frames').Clone);
  ValidateStyleClock(ARecord);
  Need((LResources.Int64s['frame_count'] = LResources.Int64s['music_frames'] +
      ARecord.Int64s['tail_frames']) and
    (LResources.Int64s['frame_count'] = LResult.Arrays['outputs'].Objects[0].Int64s['frame_count']) and
    (ARecord.Integers['sample_rate'] = LResult.Arrays['outputs'].Objects[0].Integers['sample_rate']),
    'Saved style clock differs from its completed output');
end;

function ReadStudioNamedStyle(const ACatalogRoot, AId: String): TJSONObject;
var
  LName: TScalarText;
  LJob: TJSONObject;
begin
  Need((Copy(AId, 1, 6) = 'style-') and IsDigest(Copy(AId, 7, 64)) and
    (Length(AId) = 70), 'Invalid named style identifier');
  Result := ReadStudioJSON(StyleRoot(ACatalogRoot) + AId + '.json');
  try
    Need((Result.Strings['format'] = CFormat) and (Result.Strings['id'] = AId) and
      IsDigest(Result.Strings['sha256']), 'Saved style reference is invalid');
    LName := Result.Strings['name'];
    ValidateScalarText(LName, 128, False);
    Need(NameIdentity(LName, Result.Strings['sha256']) = AId, 'Saved style name/identity differs');
    Need((Result.Int64s['bytes'] > 0) and
      (Result.Int64s['bytes'] <= MaximumStudioStyleBytes), 'Saved style byte count is invalid');
    if (Result.Find('sample_rate') = nil) and (Result.Find('tail_frames') = nil) then
    begin
      { older private references keep their bytes. Recover only proven
        clock metadata from their actual completed song, never from a model/PCM scan. }
      LJob := ReadStudioJob(ACatalogRoot, Result.Strings['source_job_id']);
      try
        AddPerformedClock(Result, LJob);
      finally
        LJob.Free;
      end;
    end;
    ValidateStyleClock(Result);
  except
    Result.Free;
    raise;
  end;
end;

function FormatStyleSliceTime(const ASec: Int64): String;
var
  LH, LM, LS: Int64;
begin
  if ASec < 0 then Exit('00:00');
  LH := ASec div 3600;
  LM := (ASec mod 3600) div 60;
  LS := ASec mod 60;
  if LH > 0 then
    Result := IntToStr(LH) + ':' + Format('%.2d:%.2d', [LM, LS])
  else
    Result := Format('%.2d:%.2d', [LM, LS]);
end;

procedure AppendUniqueStyleTag(const AArr: TJSONArray; const ATag: String);
var
  S: String;
  I: Integer;
begin
  S := Trim(ATag);
  if S = '' then Exit;
  for I := 0 to AArr.Count - 1 do
    if SameText(AArr.Strings[I], S) then Exit;
  AArr.Add(S);
end;

function InferStyleTagFromTitle(const ATitle: String): String;
var
  P: Integer;
begin
  Result := '';
  P := Pos('/', ATitle);
  if P > 1 then
    Result := Trim(Copy(ATitle, 1, P - 1));
end;

function ExtractStyleLearnedGraphJSON(const AResults: TJSONObject;
  const AStyleName: TScalarText): TJSONObject;
var
  LAcObj: TJSONObject;
begin
  Result := nil;
  if AResults = nil then Exit;
  if (AResults.Find('learned_style') <> nil) and
    (AResults.Find('learned_style').JSONType = jtObject) then
    Result := TJSONObject(AResults.Objects['learned_style'].Clone)
  else if (AResults.Find('playlist_learning') <> nil) and
    (AResults.Find('playlist_learning').JSONType = jtObject) and
    (AResults.Objects['playlist_learning'].Find('learned_style') <> nil) and
    (AResults.Objects['playlist_learning'].Find('learned_style').JSONType = jtObject) then
    Result := TJSONObject(AResults.Objects['playlist_learning'].Objects['learned_style'].Clone)
  else if (AResults.Find('style_source') <> nil) and
    (AResults.Find('style_source').JSONType = jtObject) and
    (AResults.Objects['style_source'].Find('learned_style') <> nil) and
    (AResults.Objects['style_source'].Find('learned_style').JSONType = jtObject) then
    Result := TJSONObject(AResults.Objects['style_source'].Objects['learned_style'].Clone);

  LAcObj := nil;
  if (AResults.Find('acoustic_profile') <> nil) and
    (AResults.Find('acoustic_profile').JSONType = jtObject) then
    LAcObj := AResults.Objects['acoustic_profile']
  else if (AResults.Find('playlist_learning') <> nil) and
    (AResults.Find('playlist_learning').JSONType = jtObject) and
    (AResults.Objects['playlist_learning'].Find('acoustic_profile') <> nil) and
    (AResults.Objects['playlist_learning'].Find('acoustic_profile').JSONType = jtObject) then
    LAcObj := AResults.Objects['playlist_learning'].Objects['acoustic_profile'];

  if (Result = nil) and (LAcObj <> nil) then
  begin
    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.wfc.learned-style-graph.v1');
    Result.Add('valid', True);
    Result.Add('donor_label', NativeJSONText(AStyleName));
    Result.Add('acoustic_profile', LAcObj.Clone);
  end
  else if (Result <> nil) and (Result.Find('acoustic_profile') = nil) and (LAcObj <> nil) then
    Result.Add('acoustic_profile', LAcObj.Clone);
end;

function ExtractStyleSourceProvenance(const ACatalogRoot: String;
  const AJob: TJSONObject): TJSONObject;
var
  LCurId, LNextId, LSourceTitle, LSliceLabel, LStoredSliceLabel, LFallbackTitle: String;
  LStartSec, LEndSec, LFallbackStartSec, LFallbackEndSec, LRate: Int64;
  LIsWholeTrack, LHasSlice, LHasAuthoritativeExtent, LFallbackHasSlice: Boolean;
  LHops, I, J, K: Integer;
  LCurJob, LCurRes, LStyleSrc, LStyleProv, LSrcObj, LPlItem, LOrigRef, LParentObj: TJSONObject;
  LTags, LAudSrcs, LClips, LCls, LParents: TJSONArray;
  function PickSourceParent(const Rs: TJSONObject; const Excl: String): String;
  begin
    Result := '';
    if Rs = nil then Exit;
    Result := Rs.Get('replay_source_job_id', '');
    if (Result <> '') and (Result <> Excl) then Exit;
    Result := Rs.Get('parent_job_id', '');
    if (Result <> '') and (Result <> Excl) then Exit;
    if (Rs.Find('style_source') <> nil) and (Rs.Find('style_source').JSONType = jtObject) then
    begin
      Result := Rs.Objects['style_source'].Get('source_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
    end;
    Result := '';
  end;
begin
  Result := nil;
  if (AJob = nil) or (AJob.Find('results') = nil) or
    (AJob.Find('results').JSONType <> jtObject) then Exit;
  LTags := TJSONArray.Create;
  try
    LSourceTitle := '';
    LSliceLabel := '';
    LStoredSliceLabel := '';
    LFallbackTitle := '';
    LStartSec := -1;
    LEndSec := -1;
    LFallbackStartSec := -1;
    LFallbackEndSec := -1;
    LIsWholeTrack := False;
    LHasSlice := False;
    LHasAuthoritativeExtent := False;
    LFallbackHasSlice := False;

    LCurId := AJob.Get('job_id', '');
    for LHops := 0 to 4 do
    begin
      LCurJob := nil;
      LCurRes := nil;
      try
        if LHops = 0 then
          LCurRes := AJob.Objects['results']
        else
        begin
          if LCurId = '' then Break;
          try LCurJob := ReadStudioJob(ACatalogRoot, LCurId); except LCurJob := nil; end;
          if (LCurJob <> nil) and (LCurJob.Find('results') <> nil) and
            (LCurJob.Find('results').JSONType = jtObject) then
            LCurRes := LCurJob.Objects['results'];
        end;
        if LCurRes = nil then Break;

        if (LCurRes.Find('style_source') <> nil) and
          (LCurRes.Find('style_source').JSONType = jtObject) then
        begin
          LStyleSrc := LCurRes.Objects['style_source'];
          if (LStyleSrc.Find('source_provenance') <> nil) and
            (LStyleSrc.Find('source_provenance').JSONType = jtObject) then
          begin
            LStyleProv := LStyleSrc.Objects['source_provenance'];
            if LSourceTitle = '' then
              LSourceTitle := Trim(LStyleProv.Get('source_title', ''));
            if (LStyleProv.Find('style_tags') <> nil) and
              (LStyleProv.Find('style_tags').JSONType = jtArray) then
              for I := 0 to LStyleProv.Arrays['style_tags'].Count - 1 do
                if LStyleProv.Arrays['style_tags'][I].JSONType = jtString then
                  AppendUniqueStyleTag(LTags, LStyleProv.Arrays['style_tags'].Strings[I]);
            if not LHasAuthoritativeExtent then
            begin
              if LStyleProv.Get('is_whole_track', False) then
              begin
                LIsWholeTrack := True;
                LHasAuthoritativeExtent := True;
              end
              else if Trim(LStyleProv.Get('slice_label', '')) <> '' then
              begin
                LStoredSliceLabel := Trim(LStyleProv.Get('slice_label', ''));
                LHasAuthoritativeExtent := True;
              end;
            end;
          end;
          if (LStyleSrc.Find('parents') <> nil) and
            (LStyleSrc.Find('parents').JSONType = jtArray) then
          begin
            LParents := LStyleSrc.Arrays['parents'];
            for I := 0 to LParents.Count - 1 do
              if LParents[I].JSONType = jtObject then
              begin
                LParentObj := LParents.Objects[I];
                AppendUniqueStyleTag(LTags, LParentObj.Get('name', ''));
                if (LParentObj.Find('source_provenance') <> nil) and
                  (LParentObj.Find('source_provenance').JSONType = jtObject) and
                  (LParentObj.Objects['source_provenance'].Find('style_tags') <> nil) and
                  (LParentObj.Objects['source_provenance'].Find('style_tags').JSONType = jtArray) then
                  for J := 0 to LParentObj.Objects['source_provenance'].Arrays['style_tags'].Count - 1 do
                    if LParentObj.Objects['source_provenance'].Arrays['style_tags'][J].JSONType = jtString then
                      AppendUniqueStyleTag(LTags, LParentObj.Objects['source_provenance'].Arrays['style_tags'].Strings[J]);
              end;
          end;
        end;

        if (LCurRes.Find('playlist_learning') <> nil) and
          (LCurRes.Find('playlist_learning').JSONType = jtObject) then
        begin
          if (LCurRes.Objects['playlist_learning'].Find('classification_selection') <> nil) and
            (LCurRes.Objects['playlist_learning'].Objects['classification_selection'].Find('label') <> nil) then
            AppendUniqueStyleTag(LTags,
              LCurRes.Objects['playlist_learning'].Objects['classification_selection'].Get('label', ''));
          if (LCurRes.Objects['playlist_learning'].Find('audio_sources') <> nil) and
            (LCurRes.Objects['playlist_learning'].Find('audio_sources').JSONType = jtArray) then
          begin
            LAudSrcs := LCurRes.Objects['playlist_learning'].Arrays['audio_sources'];
            for I := 0 to LAudSrcs.Count - 1 do
            begin
              if LAudSrcs[I].JSONType <> jtObject then Continue;
              LSrcObj := LAudSrcs.Objects[I];
              if (LSrcObj.Find('playlist_item') <> nil) and
                (LSrcObj.Find('playlist_item').JSONType = jtObject) then
              begin
                LPlItem := LSrcObj.Objects['playlist_item'];
                if LSourceTitle = '' then
                  LSourceTitle := Trim(LPlItem.Get('title', ''));
                if (LPlItem.Find('classifications') <> nil) and
                  (LPlItem.Find('classifications').JSONType = jtArray) then
                begin
                  LCls := LPlItem.Arrays['classifications'];
                  for J := 0 to LCls.Count - 1 do
                    if LCls[J].JSONType = jtString then
                      AppendUniqueStyleTag(LTags, LCls.Strings[J]);
                end;
                if (not LHasAuthoritativeExtent) and (LPlItem.Get('extent', '') = 'whole') then
                begin
                  LIsWholeTrack := True;
                  LHasAuthoritativeExtent := True;
                end
                else if (not LHasAuthoritativeExtent) and
                  (LPlItem.Find('clips') <> nil) and (LPlItem.Find('clips').JSONType = jtArray) then
                begin
                  LClips := LPlItem.Arrays['clips'];
                  LRate := Max(1, LPlItem.Get('sample_rate', 48000));
                  for J := 0 to LClips.Count - 1 do
                    if (LClips[J].JSONType = jtObject) and LClips.Objects[J].Get('included', False) then
                    begin
                      LStartSec := LClips.Objects[J].Get('start_frame', Int64(0)) div LRate;
                      LEndSec := LClips.Objects[J].Get('end_frame', Int64(0)) div LRate;
                      if LEndSec > LStartSec then
                      begin
                        LHasSlice := True;
                        LHasAuthoritativeExtent := True;
                      end;
                      if (LClips.Objects[J].Find('classifications') <> nil) and
                        (LClips.Objects[J].Find('classifications').JSONType = jtArray) then
                        for K := 0 to LClips.Objects[J].Arrays['classifications'].Count - 1 do
                          if LClips.Objects[J].Arrays['classifications'][K].JSONType = jtString then
                            AppendUniqueStyleTag(LTags, LClips.Objects[J].Arrays['classifications'].Strings[K]);
                      Break;
                    end;
                end;
              end;
            end;
          end;
        end;

        if (LCurRes.Find('original_reference') <> nil) and
          (LCurRes.Find('original_reference').JSONType = jtObject) then
        begin
          LOrigRef := LCurRes.Objects['original_reference'];
          if LFallbackTitle = '' then
            LFallbackTitle := Trim(LOrigRef.Get('title', ''));
          if not LFallbackHasSlice then
          begin
            if (LOrigRef.Find('parent') <> nil) and
              (LOrigRef.Find('parent').JSONType = jtObject) then
            begin
              LRate := Max(1, LOrigRef.Objects['parent'].Get('sample_rate', 48000));
              LFallbackStartSec := LOrigRef.Objects['parent'].Get('start_frame', Int64(0)) div LRate;
              LFallbackEndSec := LOrigRef.Objects['parent'].Get('end_frame', Int64(0)) div LRate;
              LFallbackHasSlice := LFallbackEndSec > LFallbackStartSec;
            end
            else if LOrigRef.Get('end_frame', Int64(0)) > LOrigRef.Get('start_frame', Int64(0)) then
            begin
              LRate := Max(1, LOrigRef.Get('sample_rate', 48000));
              LFallbackStartSec := LOrigRef.Get('start_frame', Int64(0)) div LRate;
              LFallbackEndSec := LOrigRef.Get('end_frame', Int64(0)) div LRate;
              LFallbackHasSlice := LFallbackEndSec > LFallbackStartSec;
            end;
          end;
        end;

        if (LSourceTitle <> '') and LHasAuthoritativeExtent and (LTags.Count > 0) then Break;
        LNextId := PickSourceParent(LCurRes, LCurId);
        if LNextId = '' then Break;
        LCurId := LNextId;
      finally
        LCurJob.Free;
      end;
    end;

    if (LSourceTitle = '') and (LFallbackTitle <> '') then
      LSourceTitle := LFallbackTitle;
    if (not LHasAuthoritativeExtent) and LFallbackHasSlice then
    begin
      LStartSec := LFallbackStartSec;
      LEndSec := LFallbackEndSec;
      LHasSlice := True;
    end;
    if (LTags.Count = 0) and (LSourceTitle <> '') then
      AppendUniqueStyleTag(LTags, InferStyleTagFromTitle(LSourceTitle));
    if LHasSlice then
      LSliceLabel := FormatStyleSliceTime(LStartSec) + '-' + FormatStyleSliceTime(LEndSec)
    else if LIsWholeTrack then
      LSliceLabel := 'Full Track'
    else if LStoredSliceLabel <> '' then
      LSliceLabel := LStoredSliceLabel
    else
      LSliceLabel := '';

    Result := TJSONObject.Create;
    Result.Add('is_whole_track', LIsWholeTrack);
    Result.Add('slice_label', LSliceLabel);
    Result.Add('source_title', LSourceTitle);
    Result.Add('style_tags', LTags);
    LTags := nil;
  finally
    LTags.Free;
  end;
end;

function IsStyleRecordBlendChild(const ARecord: TJSONObject): Boolean;
var
  LAnc: TJSONObject;
  LNodes: TJSONArray;
  I: Integer;
begin
  Result := False;
  if ARecord = nil then Exit;
  if (ARecord.Find('blend_plan') <> nil) and (ARecord.Find('blend_plan').JSONType = jtObject) then
    Exit(True);
  if (ARecord.Find('parent_styles') <> nil) and (ARecord.Find('parent_styles').JSONType = jtArray) and
     (ARecord.Arrays['parent_styles'].Count >= 2) then
    Exit(True);
  if (ARecord.Find('style_ancestry') <> nil) and (ARecord.Find('style_ancestry').JSONType = jtObject) then
  begin
    LAnc := ARecord.Objects['style_ancestry'];
    if LAnc.Find('is_blend_child') <> nil then
      Exit(LAnc.Get('is_blend_child', False));
    if (LAnc.Find('nodes') <> nil) and (LAnc.Find('nodes').JSONType = jtArray) then
    begin
      LNodes := LAnc.Arrays['nodes'];
      for I := 0 to LNodes.Count - 1 do
        if (LNodes[I].JSONType = jtObject) and
           ((LNodes.Objects[I].Get('kind', 0) >= 2) or
            (Pos('blend', LowerCase(LNodes.Objects[I].Get('kind_name', ''))) > 0)) then
          Exit(True);
    end;
  end;
end;

procedure AddStudioStyleSummary(const ARecord, ARow: TJSONObject);
var
  LLearnedObj, LSettingsObj, LMgObj: TJSONObject;
  LBarCount, LMotifCount, LAdaptPct: Integer;
  LHasLearned, LAdaptEnabled, LIsBlendChild: Boolean;
begin
  LHasLearned := False;
  LBarCount := 0;
  LMotifCount := 0;
  LAdaptEnabled := False;
  LAdaptPct := 0;
  if (ARecord.Find('learned_style') <> nil) and
    (ARecord.Find('learned_style').JSONType = jtObject) then
  begin
    LLearnedObj := ARecord.Objects['learned_style'];
    LHasLearned := LLearnedObj.Get('valid', False);
    if (LLearnedObj.Find('production_corpus') <> nil) and
      (LLearnedObj.Find('production_corpus').JSONType = jtObject) then
      LBarCount := LLearnedObj.Objects['production_corpus'].Get('source_bar_count', 0);
    if (LLearnedObj.Find('motif_bank') <> nil) and
      (LLearnedObj.Find('motif_bank').JSONType = jtObject) then
      LMotifCount := LLearnedObj.Objects['motif_bank'].Get('motif_count', 0);
  end;
  if (ARecord.Find('settings') <> nil) and
    (ARecord.Find('settings').JSONType = jtObject) then
  begin
    LSettingsObj := ARecord.Objects['settings'];
    if LSettingsObj.Get('tempo_bpm', 0) > 0 then
      ARow.Add('tempo_bpm', LSettingsObj.Integers['tempo_bpm']);
    if (LSettingsObj.Find('multi_graph') <> nil) and
      (LSettingsObj.Find('multi_graph').JSONType = jtObject) then
    begin
      LMgObj := LSettingsObj.Objects['multi_graph'];
      LAdaptEnabled := LMgObj.Get('adaptive_timbre_enabled', False);
      LAdaptPct := Max(0, Min(100, LMgObj.Get('adaptive_timbre_pct', 0)));
      if LAdaptPct <= 0 then LAdaptEnabled := False;
    end;
  end;
  ARow.Add('has_learned_style', LHasLearned);
  ARow.Add('learned_bar_count', LBarCount);
  ARow.Add('mined_motif_count', LMotifCount);
  ARow.Add('adaptive_timbre_enabled', LAdaptEnabled);
  ARow.Add('adaptive_timbre_pct', LAdaptPct);
  LIsBlendChild := IsStyleRecordBlendChild(ARecord);
  if (ARecord.Find('style_ancestry') <> nil) and
     (ARecord.Find('style_ancestry').JSONType = jtObject) then
  begin
    ARow.Add('ancestry_depth', ARecord.Objects['style_ancestry'].Get('depth', 0));
    ARow.Add('archive_node_count', ARecord.Objects['style_ancestry'].Get('archive_node_count', 1));
    ARow.Add('unique_source_count', ARecord.Objects['style_ancestry'].Get('unique_source_count', 0));
    ARow.Add('duplicate_source_count', ARecord.Objects['style_ancestry'].Get('duplicate_source_count', 0));
    ARow.Add('is_blend_child', LIsBlendChild);
  end
  else
  begin
    ARow.Add('ancestry_depth', 0);
    ARow.Add('archive_node_count', 1);
    ARow.Add('is_blend_child', LIsBlendChild);
  end;
  ARow.Add('has_blend_analysis', ARecord.Find('style_blend_analysis') <> nil);
  if (ARecord.Find('kept_relationships') <> nil) and
     (ARecord.Find('kept_relationships').JSONType = jtArray) then
    ARow.Add('kept_relationship_count', ARecord.Arrays['kept_relationships'].Count)
  else
    ARow.Add('kept_relationship_count', 0);
end;

function ListStudioStyles(const ACatalogRoot: String): TJSONObject;
var
  LSearch: TSearchRec;
  LRows, LErrors: TJSONArray;
  LRecord, LRow, LSwap: TJSONObject;
  LItems: array of TJSONObject;
  LId: String;
  LCount, LItemCount, I, J: Integer;
  LCreatedMs, LMsA, LMsB: Int64;
begin
  Result := TJSONObject.Create(['format', 'pythian.studio.styles.v1']);
  LRows := TJSONArray.Create;
  LErrors := TJSONArray.Create;
  Result.Add('styles', LRows);
  Result.Add('errors', LErrors);
  LCount := 0;
  LItemCount := 0;
  LItems := nil;
  try
    try
      if FindFirst(NativeFilePath(StyleRoot(ACatalogRoot) + '*.json'), faAnyFile, LSearch) = 0 then
      begin
        try
          repeat
            Inc(LCount);
            Need(LCount <= CMaximumStyles, 'Saved style catalog exceeds128 entries');
            LId := ChangeFileExt(LSearch.Name, '');
            try
              Need((LSearch.Attr and faDirectory) = 0, 'Unexpected directory in saved styles');
              LRecord := ReadStudioNamedStyle(ACatalogRoot, LId);
              try
                LCreatedMs := StyleCreatedAtMs(ACatalogRoot, LId, LRecord);
                LRow := TJSONObject.Create(['id', LId, 'name', LRecord.Find('name').Clone,
                  'sha256', LRecord.Strings['sha256'], 'bytes', LRecord.Int64s['bytes'],
                  'created_at_ms', LCreatedMs,
                  'provider_count', LRecord.Integers['provider_count'],
                  'source_count', LRecord.Integers['source_count'],
                  'source_job_id', LRecord.Strings['source_job_id'],
                  'sample_rate', LRecord.Integers['sample_rate'],
                  'tail_frames', LRecord.Int64s['tail_frames'],
                  'preferred_duration_ms', LRecord.Int64s['preferred_duration_ms'],
                  'has_form', LRecord.Booleans['has_form'],
                  'production_enabled', LRecord.Get('production_enabled', False)]);
                try
                  AddStudioStyleSummary(LRecord, LRow);
                except
                  LRow.Free;
                  raise;
                end;
                SetLength(LItems, LItemCount + 1);
                LItems[LItemCount] := LRow;
                Inc(LItemCount);
              finally LRecord.Free end;
            except
              on E: Exception do LErrors.Add(TJSONObject.Create(['id', LId, 'error', E.Message]));
            end;
          until FindNext(LSearch) <> 0;
        finally FindClose(LSearch) end;
      end;
      { Sort newest-created first, deterministic id tie-break }
      for I := 0 to LItemCount - 2 do
        for J := I + 1 to LItemCount - 1 do
        begin
          LMsA := LItems[I].Get('created_at_ms', Int64(0));
          LMsB := LItems[J].Get('created_at_ms', Int64(0));
          if (LMsB > LMsA) or
            ((LMsB = LMsA) and (CompareStr(LItems[J].Strings['id'], LItems[I].Strings['id']) < 0)) then
          begin
            LSwap := LItems[I];
            LItems[I] := LItems[J];
            LItems[J] := LSwap;
          end;
        end;
      for I := 0 to LItemCount - 1 do
      begin
        LRows.Add(LItems[I]);
        LItems[I] := nil;
      end;
    finally
      for I := 0 to High(LItems) do
        LItems[I].Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function SaveStudioStyle(const ACatalogRoot: String; const AWrite: TJSONObject): TJSONObject;
var
  LJob, LResults, LCandidate, LRecord, LList, LLearnedStyle, LSrcProv, LParentStyleRec: TJSONObject;
  LOpening, LBank, LSettings, LParentSrc, LParentItem, LRelIn, LRelOut: TJSONObject;
  LKept, LParentsArr, LParentRefs, LKeepRelIn, LKeepRelOut, LParentKeepRels, LPhrasesArr, LBridgesArr, LMotifsArr: TJSONArray;
  LMode, LKeepRelMode, LKeepBehText, LKey, LRelId, LResolvedRelId, LRelKind, LRelRole, LRelSpan, LRelLbl, LRelOrigin, LBundleErr, LParentStyleId: String;
  LEnd, I, J, K, LExpectedKeys, LRelSteps, LRelWeight, LRelPhrase, LRelSBar, LRelEBar, LRelMatchCount: Integer;
  LName: TScalarText;
  LId, LPath, LHash: String;
  LBytes: TAudioBytes;
  LProductionEnabled, LHasDiscovery, LRelLocked, LExistsDup: Boolean;
  LBehBundle: TMusicalBehaviorBundle;
  LParentIds: TStringList;

  procedure ResolveJobCallAnswerRelation(const ARelId: String; const APhraseIdx: Integer;
    out AResolvedId: String; out AMatchCount: Integer);
  var
    BI, MI, EI, LSlotIdx, LFirstS, LSecS, LSpanS, LSrVal: Integer;
    LBrObj, LMObj, LExObj, LRlObj: TJSONObject;
    LExs: TJSONArray;
    LCandId, LSrcId, LTrimId: String;
    LF0, LF1: Int64;
    LSeen: TStringList;
    procedure AddCandidate(const AId: String);
    var T: String;
    begin
      T := Trim(AId);
      if T = '' then Exit;
      if (LTrimId <> '') and (T <> LTrimId) then Exit;
      if LSeen.IndexOf(T) < 0 then
        LSeen.Add(T);
    end;
  begin
    AResolvedId := '';
    AMatchCount := 0;
    LTrimId := Trim(ARelId);
    if (LPhrasesArr <> nil) and (APhraseIdx >= LPhrasesArr.Count) then Exit;
    LSeen := TStringList.Create;
    try
      if LBridgesArr <> nil then
        for BI := 0 to LBridgesArr.Count - 1 do
          if LBridgesArr[BI].JSONType = jtObject then
          begin
            LBrObj := LBridgesArr.Objects[BI];
            if (APhraseIdx >= 0) and (LBrObj.Get('phrase_index', -1) <> APhraseIdx) then Continue;
            AddCandidate(LBrObj.Get('relation_id', ''));
          end;
      if LMotifsArr <> nil then
      begin
        LSlotIdx := -1;
        if (APhraseIdx >= 0) and (LPhrasesArr <> nil) and (APhraseIdx < LPhrasesArr.Count) and
           (LPhrasesArr[APhraseIdx].JSONType = jtObject) then
          LSlotIdx := LPhrasesArr.Objects[APhraseIdx].Get('motif_slot', -1);
        for MI := 0 to LMotifsArr.Count - 1 do
        begin
          if (LSlotIdx >= 0) and (MI <> LSlotIdx) then Continue;
          if LMotifsArr[MI].JSONType <> jtObject then Continue;
          LMObj := LMotifsArr.Objects[MI];
          if (LMObj.Find('examples') = nil) or (LMObj.Find('examples').JSONType <> jtArray) then Continue;
          LExs := LMObj.Arrays['examples'];
          for EI := 0 to LExs.Count - 1 do
          begin
            if LExs[EI].JSONType <> jtObject then Continue;
            LExObj := LExs.Objects[EI];
            if (LExObj.Find('reply_link') = nil) or (LExObj.Find('reply_link').JSONType <> jtObject) then Continue;
            LRlObj := LExObj.Objects['reply_link'];
            LFirstS := LRlObj.Get('first_step', 0);
            LSecS := LRlObj.Get('second_step', 0);
            LSpanS := LRlObj.Get('steps', 0);
            if LSpanS <= 0 then Continue;
            LSrcId := LExObj.Get('source_id', '');
            LSrVal := LExObj.Get('sample_rate', 48000);
            LF0 := LExObj.Get('first_frame', Int64(0));
            LF1 := LExObj.Get('end_frame', Int64(0));
            LCandId := MakeSourceRelationId(mrkCallAnswer, LSrcId, LSrVal, LF0, LF1,
              LFirstS, LSecS, LSpanS);
            AddCandidate(LCandId);
          end;
        end;
      end;
      AMatchCount := LSeen.Count;
      if AMatchCount = 1 then
        AResolvedId := LSeen[0];
    finally
      LSeen.Free;
    end;
  end;

  function SameKeptRelKey(const A, B: TJSONObject): Boolean;
  begin
    Result := (LowerCase(Trim(A.Get('kind', ''))) = LowerCase(Trim(B.Get('kind', '')))) and
      (Trim(A.Get('relation_id', '')) = Trim(B.Get('relation_id', ''))) and
      (LowerCase(Trim(A.Get('role', ''))) = LowerCase(Trim(B.Get('role', '')))) and
      (LowerCase(Trim(A.Get('origin', 'kept_discovery'))) = LowerCase(Trim(B.Get('origin', 'kept_discovery')))) and
      (A.Get('phrase_index', -1) = B.Get('phrase_index', -1)) and
      (A.Get('start_bar', -1) = B.Get('start_bar', -1)) and
      (A.Get('end_bar', -1) = B.Get('end_bar', -1));
  end;
begin
  Need((AWrite <> nil) and
    (AWrite.Find('format') <> nil) and (AWrite.Find('format').JSONType = jtString) and
    (AWrite.Strings['format'] = 'pythian.studio.style.write.v1') and
    (AWrite.Find('job_id') <> nil) and (AWrite.Find('job_id').JSONType = jtString) and
    (AWrite.Find('name') <> nil) and (AWrite.Find('name').JSONType = jtString),
    'Choose a finished track and a style name');
  LExpectedKeys := 3 + Ord(AWrite.Find('keep_entrance') <> nil) +
    Ord(AWrite.Find('keep_relationships') <> nil) +
    Ord(AWrite.Find('keep_relationships_mode') <> nil) +
    Ord(AWrite.Find('keep_behaviors') <> nil);
  Need(AWrite.Count = LExpectedKeys, 'Unsupported field in style save request');
  for I := 0 to AWrite.Count - 1 do
  begin
    LKey := AWrite.Names[I];
    Need((LKey = 'format') or (LKey = 'job_id') or (LKey = 'name') or
         (LKey = 'keep_entrance') or (LKey = 'keep_relationships') or
         (LKey = 'keep_relationships_mode') or
         (LKey = 'keep_behaviors'), 'Unsupported style save field: ' + LKey);
  end;
  LKeepRelMode := LowerCase(Trim(AWrite.Get('keep_relationships_mode', 'append')));
  if AWrite.Find('keep_relationships_mode') <> nil then
    Need((LKeepRelMode = 'append') or (LKeepRelMode = 'replace'),
      'keep_relationships_mode must be append or replace');
  LName := AWrite.Strings['name'];
  ValidateScalarText(LName, 128, False);
  LMode := AWrite.Get('keep_entrance', '');
  if AWrite.Find('keep_entrance') <> nil then
    Need((LMode = 'prefer') or (LMode = 'lock'), 'Choose prefer or lock for the drum entrance');
  LKeepRelIn := nil;
  if AWrite.Find('keep_relationships') <> nil then
  begin
    Need(AWrite.Find('keep_relationships').JSONType = jtArray, 'keep_relationships must be an array');
    LKeepRelIn := AWrite.Arrays['keep_relationships'];
    Need(LKeepRelIn.Count <= 32, 'At most 32 relationship discoveries can be kept at once');
  end;
  LKeepBehText := '';
  if AWrite.Find('keep_behaviors') <> nil then
  begin
    Need(AWrite.Find('keep_behaviors').JSONType = jtString, 'keep_behaviors must be serialized behavior text');
    LKeepBehText := Trim(AWrite.Strings['keep_behaviors']);
    if LKeepBehText <> '' then
      Need(DecodeBehaviorBundleText(LKeepBehText, LBehBundle, LBundleErr),
        'Invalid keep_behaviors bundle: ' + LBundleErr);
  end;
  LHasDiscovery := (LMode <> '') or ((LKeepRelIn <> nil) and (LKeepRelIn.Count > 0)) or (LKeepBehText <> '');
  LJob := ReadStudioJob(ACatalogRoot, AWrite.Strings['job_id']);
  LRecord := nil;
  try
    Need((LJob.Strings['status'] = 'completed') and
      (LJob.Objects['results'].Find('style_candidate') <> nil),
      'This track has no saved model. Generate a new track to save its style.');
    LResults := LJob.Objects['results'];
    LCandidate := LResults.Objects['style_candidate'];
    Need(LCandidate.Strings['status'] = 'ready', LCandidate.Get('reason', 'This style is unavailable'));
    LHash := LCandidate.Strings['sha256'];
    LBytes := ReadStudioStyleBytes(ACatalogRoot, LHash);
    Need(Length(LBytes) = LCandidate.Int64s['bytes'], 'Saved style length differs from its job');
    LId := NameIdentity(LName, LHash);
    LPath := StyleRoot(ACatalogRoot) + LId + '.json';
    if FileExists(NativeFilePath(LPath)) then
    begin
      Need(not LHasDiscovery, 'Keep a discovery under a new style name to preserve the earlier version');
      Exit(ReadStudioNamedStyle(ACatalogRoot, LId));
    end;
    LList := ListStudioStyles(ACatalogRoot);
    try
      Need(LList.Arrays['styles'].Count + LList.Arrays['errors'].Count < CMaximumStyles,
        'Saved style catalog is full');
    finally LList.Free end;
    LProductionEnabled := (LResults.Find('production_graph') <> nil) and
      (LResults.Find('production_graph').JSONType = jtObject) and
      LResults.Objects['production_graph'].Get('enabled', False);
    LRecord := TJSONObject.Create(['format', CFormat, 'id', LId,
      'name', NativeJSONText(LName), 'sha256', LHash, 'bytes', Length(LBytes),
      'created_at_ms', StyleNowUtcMs,
      'source_job_id', LJob.Strings['job_id'],
      'provider_count', LCandidate.Integers['provider_count'],
      'source_count', LCandidate.Integers['source_count'],
      'contribution_count', LCandidate.Integers['contribution_count'],
      'corpus_revision', LCandidate.Strings['corpus_revision'],
      'preferred_duration_ms', LResults.Objects['decisions'].Int64s['music_frames'] *
        1000 div LResults.Arrays['outputs'].Objects[0].Integers['sample_rate'],
      'has_form', LResults.Find('sections') <> nil,
      'production_enabled', LProductionEnabled]);
    AddPerformedClock(LRecord, LJob);
    LSettings := TJSONObject(LResults.Objects['settings'].Clone);
    LRecord.Add('settings', LSettings);
    { A take's one-off instructions are not a durable preference. }
    if LSettings.Find('multi_graph') <> nil then LSettings.Objects['multi_graph'].Delete('directions');
    if LResults.Find('original_reference') <> nil then
      LRecord.Add('original_reference', LResults.Objects['original_reference'].Clone);
    LLearnedStyle := ExtractStyleLearnedGraphJSON(LResults, LName);
    if LLearnedStyle <> nil then
      LRecord.Add('learned_style', LLearnedStyle);
    if LMode <> '' then
    begin
      Need((LLearnedStyle <> nil) and (LLearnedStyle.Find('motif_bank') <> nil) and
        (LResults.Find('phrase_graph') <> nil) and
        (LResults.Objects['phrase_graph'].Find('opening') <> nil),
        'This take has no directed guitar opening');
      LOpening := LResults.Objects['phrase_graph'].Objects['opening'];
      LEnd := LOpening.Get('phrase_end_step', 0);
      Need((LEnd >= 2) and (LEnd <= 16) and (LOpening.Get('kit_eligible_step', 0) = LEnd),
        'Only a solved wait for the guitar can be kept');
      LBank := LLearnedStyle.Objects['motif_bank'];
      if LBank.Find('kept_entrances') = nil then LBank.Add('kept_entrances', TJSONArray.Create);
      LKept := LBank.Arrays['kept_entrances'];
      Need(LKept.Count < 64, 'Style already has 64 saved entrances');
      for I := 0 to LKept.Count - 1 do
        Need(LKept.Objects[I].Get('job_id', '') <> LJob.Strings['job_id'], 'Entrance already kept');
      LKept.Add(TJSONObject.Create(['job_id', LJob.Strings['job_id'], 'end_step', LEnd,
        'locked', LMode = 'lock']));
    end;
    { Explicitly kept relationship discoveries (single canonical kept_relationships
      source of truth — NEVER duplicated into kept_behavior_bundle!) validated
      strictly against the parent job, with explicit append vs replace carry-forward. }
    LPhrasesArr := nil;
    if (LResults.Find('phrase_graph') <> nil) and (LResults.Find('phrase_graph').JSONType = jtObject) and
       (LResults.Objects['phrase_graph'].Find('phrases') <> nil) and
       (LResults.Objects['phrase_graph'].Find('phrases').JSONType = jtArray) then
      LPhrasesArr := LResults.Objects['phrase_graph'].Arrays['phrases'];
    LBridgesArr := nil;
    if (LResults.Find('recorded_bridges') <> nil) and (LResults.Find('recorded_bridges').JSONType = jtArray) then
      LBridgesArr := LResults.Arrays['recorded_bridges'];
    LMotifsArr := nil;
    if (LLearnedStyle <> nil) and (LLearnedStyle.Find('motif_bank') <> nil) and
       (LLearnedStyle.Find('motif_bank').JSONType = jtObject) and
       (LLearnedStyle.Objects['motif_bank'].Find('motifs') <> nil) and
       (LLearnedStyle.Objects['motif_bank'].Find('motifs').JSONType = jtArray) then
      LMotifsArr := LLearnedStyle.Objects['motif_bank'].Arrays['motifs'];

    LParentIds := TStringList.Create;
    try
      if (LResults.Find('style_source') <> nil) and (LResults.Find('style_source').JSONType = jtObject) then
      begin
        LParentStyleId := Trim(LResults.Objects['style_source'].Get('id', ''));
        if (LParentStyleId <> '') and (LParentIds.IndexOf(LParentStyleId) < 0) then
          LParentIds.Add(LParentStyleId);
        if (LResults.Objects['style_source'].Find('parents') <> nil) and
           (LResults.Objects['style_source'].Find('parents').JSONType = jtArray) then
          for I := 0 to LResults.Objects['style_source'].Arrays['parents'].Count - 1 do
            if LResults.Objects['style_source'].Arrays['parents'][I].JSONType = jtObject then
            begin
              LParentStyleId := Trim(LResults.Objects['style_source'].Arrays['parents'].Objects[I].Get('id', ''));
              if (LParentStyleId <> '') and (LParentIds.IndexOf(LParentStyleId) < 0) then
                LParentIds.Add(LParentStyleId);
            end;
      end;
      if (LParentIds.Count = 0) and (LJob.Find('request') <> nil) and (LJob.Find('request').JSONType = jtObject) then
      begin
        LParentStyleId := Trim(LJob.Objects['request'].Get('style_id', ''));
        if (LParentStyleId <> '') and (LParentIds.IndexOf(LParentStyleId) < 0) then
          LParentIds.Add(LParentStyleId);
        if (LJob.Objects['request'].Find('style_blend') <> nil) and
           (LJob.Objects['request'].Find('style_blend').JSONType = jtObject) then
        begin
          LParentStyleId := Trim(LJob.Objects['request'].Objects['style_blend'].Get('right_style_id', ''));
          if (LParentStyleId <> '') and (LParentIds.IndexOf(LParentStyleId) < 0) then
            LParentIds.Add(LParentStyleId);
        end;
      end;

      LKeepRelOut := TJSONArray.Create;
      try
        if LKeepRelMode <> 'replace' then
        begin
          { Carry forward & deduplicate kept_relationships across ALL parent styles
            (single parent or multi-parent reblend), preserving exact origin
            (kept_discovery vs authored_guidance) and stable relation_id. }
          for K := 0 to LParentIds.Count - 1 do
          begin
            LParentStyleRec := nil;
            try
              LParentStyleRec := ReadStudioNamedStyle(ACatalogRoot, LParentIds[K]);
              if LParentStyleRec <> nil then
              begin
                if (LParentStyleRec.Find('kept_relationships') <> nil) and
                   (LParentStyleRec.Find('kept_relationships').JSONType = jtArray) then
                begin
                  LParentKeepRels := LParentStyleRec.Arrays['kept_relationships'];
                  for I := 0 to LParentKeepRels.Count - 1 do
                    if LParentKeepRels[I].JSONType = jtObject then
                    begin
                      LRelOut := TJSONObject(LParentKeepRels.Objects[I].Clone);
                      LExistsDup := False;
                      for J := 0 to LKeepRelOut.Count - 1 do
                        if SameKeptRelKey(LKeepRelOut.Objects[J], LRelOut) then
                        begin
                          LExistsDup := True;
                          Break;
                        end;
                      if LExistsDup then
                        LRelOut.Free
                      else if LKeepRelOut.Count < 32 then
                        LKeepRelOut.Add(LRelOut)
                      else
                        LRelOut.Free;
                    end;
                end;
                if (LKeepBehText = '') and
                   (LParentStyleRec.Find('kept_behavior_bundle') <> nil) and
                   (LParentStyleRec.Find('kept_behavior_bundle').JSONType = jtString) then
                begin
                  if Pos('PYTHIAN_BEHAVIOR_BUNDLE|v1|kept_', LParentStyleRec.Strings['kept_behavior_bundle']) <> 1 then
                    LKeepBehText := Trim(LParentStyleRec.Strings['kept_behavior_bundle']);
                end;
              end;
            except
              { Skip unreadable parent metadata rather than aborting style save }
            end;
            FreeAndNil(LParentStyleRec);
          end;
        end;

        if (LKeepRelIn <> nil) and (LKeepRelIn.Count > 0) then
        begin
          for I := 0 to LKeepRelIn.Count - 1 do
          begin
            Need(LKeepRelIn[I].JSONType = jtObject, 'keep_relationships entries must be objects');
            LRelIn := LKeepRelIn.Objects[I];
            LRelKind := LowerCase(Trim(LRelIn.Get('kind', 'answer_return')));
            Need((LRelKind = 'answer_return') or (LRelKind = 'rest_before_answer'),
              'keep_relationships kind must be answer_return or rest_before_answer');
            LRelId := Trim(LRelIn.Get('relation_id', ''));
            LRelRole := LowerCase(Trim(LRelIn.Get('role', 'lead')));
            if LRelRole = '' then LRelRole := 'lead';
            LRelSpan := Trim(LRelIn.Get('source_span', ''));
            LRelLbl := Trim(LRelIn.Get('label', ''));
            if LRelLbl = '' then LRelLbl := 'kept_discovery_' + IntToStr(I + 1);
            LRelPhrase := LRelIn.Get('phrase_index', -1);
            LRelSBar := LRelIn.Get('start_bar', -1);
            LRelEBar := LRelIn.Get('end_bar', -1);
            LRelSteps := Max(1, Min(4, LRelIn.Get('steps', 1)));
            LRelWeight := Max(1, Min(64, LRelIn.Get('weight', 6)));
            LRelLocked := LRelIn.Get('locked', False);
            LRelOrigin := LowerCase(Trim(LRelIn.Get('origin', 'kept_discovery')));
            if LRelOrigin = '' then LRelOrigin := 'kept_discovery';
            Need((LRelOrigin = 'kept_discovery') or (LRelOrigin = 'authored_guidance'),
              'keep_relationships origin must be kept_discovery or authored_guidance');

            if LRelKind = 'answer_return' then
            begin
              Need((LRelRole = 'lead') or (LRelRole = 'voice:lead'),
                'keep_relationships answer_return role must be lead');
              if (LPhrasesArr <> nil) and (LRelPhrase >= LPhrasesArr.Count) then
                raise EAudio.Create(Format(
                  'keep_relationships phrase_index %d is out of range for parent job (%d phrases)',
                  [LRelPhrase, LPhrasesArr.Count]));
              if LRelOrigin = 'kept_discovery' then
              begin
                ResolveJobCallAnswerRelation(LRelId, LRelPhrase, LResolvedRelId, LRelMatchCount);
                if LRelId <> '' then
                  Need(LRelMatchCount > 0, Format(
                    'keep_relationships discovery "%s" (phrase=%d) does not exist in parent job',
                    [LRelId, LRelPhrase]))
                else if LRelMatchCount = 1 then
                  LRelId := LResolvedRelId
                else if LRelMatchCount > 1 then
                  raise EAudio.Create(Format(
                    'Ambiguous kept_discovery answer_return (phrase=%d) matches %d relations; provide a stable relation_id or save with origin="authored_guidance"',
                    [LRelPhrase, LRelMatchCount]))
                else
                  raise EAudio.Create(Format(
                    'Ambiguous kept_discovery answer_return (phrase=%d) matches no relation in parent job; provide a valid relation_id or save with origin="authored_guidance"',
                    [LRelPhrase]));
              end;
            end
            else
            begin
              Need((LRelRole = 'bass') or (LRelRole = 'harmony') or (LRelRole = 'lead') or
                   (LRelRole = 'kick') or (LRelRole = 'snare') or (LRelRole = 'hat'),
                'keep_relationships rest_before_answer role is invalid: ' + LRelRole);
              if (LPhrasesArr <> nil) and (LRelPhrase >= LPhrasesArr.Count) then
                raise EAudio.Create(Format(
                  'keep_relationships phrase_index %d is out of range for parent job (%d phrases)',
                  [LRelPhrase, LPhrasesArr.Count]));
              if LRelOrigin = 'kept_discovery' then
              begin
                ResolveJobCallAnswerRelation(LRelId, LRelPhrase, LResolvedRelId, LRelMatchCount);
                if LRelId <> '' then
                  Need(LRelMatchCount > 0, Format(
                    'keep_relationships relation "%s" does not exist in parent job', [LRelId]))
                else if LRelMatchCount = 1 then
                  LRelId := LResolvedRelId
                else if LRelMatchCount > 1 then
                  raise EAudio.Create(Format(
                    'Ambiguous kept_discovery rest_before_answer (phrase=%d) matches %d relations; provide a stable relation_id or save with origin="authored_guidance"',
                    [LRelPhrase, LRelMatchCount]))
                else
                  raise EAudio.Create(Format(
                    'Ambiguous kept_discovery rest_before_answer (phrase=%d) matches no relation in parent job; provide a valid relation_id or save with origin="authored_guidance"',
                    [LRelPhrase]));
              end;
            end;

            LRelOut := TJSONObject.Create([
              'kind', LRelKind,
              'relation_id', LRelId,
              'role', LRelRole,
              'phrase_index', LRelPhrase,
              'start_bar', LRelSBar,
              'end_bar', LRelEBar,
              'steps', LRelSteps,
              'weight', LRelWeight,
              'locked', LRelLocked,
              'origin', LRelOrigin,
              'source_job_id', LJob.Strings['job_id'],
              'source_span', LRelSpan,
              'label', LRelLbl]);
            LExistsDup := False;
            for J := 0 to LKeepRelOut.Count - 1 do
              if SameKeptRelKey(LKeepRelOut.Objects[J], LRelOut) then
              begin
                LKeepRelOut.Items[J] := LRelOut;
                LExistsDup := True;
                Break;
              end;
            if not LExistsDup then
            begin
              Need(LKeepRelOut.Count < 32, 'Style cannot exceed 32 kept relationships');
              LKeepRelOut.Add(LRelOut);
            end;
          end;
        end;

        if LKeepRelOut.Count > 0 then
        begin
          LRecord.Add('kept_relationships', LKeepRelOut);
          LKeepRelOut := nil;
        end;
      finally
        LKeepRelOut.Free;
      end;
    finally
      LParentIds.Free;
    end;
    if LKeepBehText <> '' then
      LRecord.Add('kept_behavior_bundle', LKeepBehText);
    LSrcProv := ExtractStyleSourceProvenance(ACatalogRoot, LJob);
    if LSrcProv <> nil then
      LRecord.Add('source_provenance', LSrcProv);
    if (LResults.Find('style_ancestry') <> nil) and
       (LResults.Find('style_ancestry').JSONType = jtObject) then
      LRecord.Add('style_ancestry', LResults.Objects['style_ancestry'].Clone);
    if (LResults.Find('style_blend_analysis') <> nil) and
       (LResults.Find('style_blend_analysis').JSONType = jtObject) then
      LRecord.Add('style_blend_analysis', LResults.Objects['style_blend_analysis'].Clone);
    if (LResults.Find('blend_plan') <> nil) and
       (LResults.Find('blend_plan').JSONType = jtObject) then
      LRecord.Add('blend_plan', LResults.Objects['blend_plan'].Clone);
    { Retain compact immutable references to direct parent styles without duplicating
      any source PCM, observation ledgers, or .pysg model payloads. }
    if (LResults.Find('style_source') <> nil) and
       (LResults.Find('style_source').JSONType = jtObject) and
       (LResults.Objects['style_source'].Find('parents') <> nil) and
       (LResults.Objects['style_source'].Find('parents').JSONType = jtArray) then
    begin
      LParentsArr := LResults.Objects['style_source'].Arrays['parents'];
      LParentRefs := TJSONArray.Create;
      for I := 0 to LParentsArr.Count - 1 do
        if LParentsArr[I].JSONType = jtObject then
        begin
          LParentSrc := LParentsArr.Objects[I];
          LParentItem := TJSONObject.Create([
            'side', I,
            'id', LParentSrc.Get('id', ''),
            'name', LParentSrc.Get('name', ''),
            'sha256', LParentSrc.Get('sha256', ''),
            'source_count', LParentSrc.Get('source_count', 0)]);
          LParentRefs.Add(LParentItem);
        end;
      if LParentRefs.Count > 0 then
        LRecord.Add('parent_styles', LParentRefs)
      else
        LParentRefs.Free;
    end;
    try WriteStudioJSONNew(LPath, LRecord);
    except if not FileExists(NativeFilePath(LPath)) then raise end;
    Result := ReadStudioNamedStyle(ACatalogRoot, LId);
  finally
    LRecord.Free;
    LJob.Free;
  end;
end;

function RenameStudioStyle(const ACatalogRoot: String; const ABody: TJSONObject): TJSONObject;
var
  LOldId, LNewId, LOldPath, LNewPath: String;
  LNewName: TScalarText;
  LRecord, LVerified: TJSONObject;
  LCreatedMs: Int64;
begin
  Need((ABody <> nil) and
    (ABody.Find('style_id') <> nil) and (ABody.Find('style_id').JSONType = jtString) and
    (ABody.Find('name') <> nil) and (ABody.Find('name').JSONType = jtString),
    'Choose a saved style and a new style name');
  LOldId := Trim(ABody.Strings['style_id']);
  LNewName := Trim(ABody.Strings['name']);
  ValidateScalarText(LNewName, 128, False);
  LRecord := ReadStudioNamedStyle(ACatalogRoot, LOldId);
  try
    LCreatedMs := StyleCreatedAtMs(ACatalogRoot, LOldId, LRecord);
    if LCreatedMs <= 0 then LCreatedMs := StyleNowUtcMs;
    LNewId := NameIdentity(LNewName, LRecord.Strings['sha256']);
    if LNewId = LOldId then
    begin
      Result := TJSONObject.Create(['format', 'pythian.studio.style.rename.v1',
        'old_id', LOldId, 'id', LOldId, 'name', NativeJSONText(LNewName),
        'created_at_ms', LCreatedMs, 'renamed', False]);
      Exit;
    end;
    LNewPath := StyleRoot(ACatalogRoot) + LNewId + '.json';
    Need(not FileExists(NativeFilePath(LNewPath)),
      'A saved style with that name already exists for this model');
    LRecord.Strings['id'] := LNewId;
    LRecord.Strings['name'] := NativeJSONText(LNewName);
    if LRecord.Find('created_at_ms') = nil then
      LRecord.Add('created_at_ms', LCreatedMs);
    if LRecord.Find('updated_at_ms') <> nil then
      LRecord.Delete('updated_at_ms');
    LRecord.Add('updated_at_ms', StyleNowUtcMs);
    WriteStudioJSONNew(LNewPath, LRecord);
    LVerified := ReadStudioNamedStyle(ACatalogRoot, LNewId);
    LVerified.Free;
    LOldPath := NativeFilePath(StyleRoot(ACatalogRoot) + LOldId + '.json');
    Need(DeleteFile(LOldPath), 'Saved renamed style, but could not remove previous style entry');
    Result := TJSONObject.Create(['format', 'pythian.studio.style.rename.v1',
      'old_id', LOldId, 'id', LNewId, 'name', NativeJSONText(LNewName),
      'created_at_ms', LCreatedMs, 'renamed', True]);
  finally
    LRecord.Free;
  end;
end;

function DeleteStudioStyle(const ACatalogRoot: String; const ABody: TJSONObject): TJSONObject;
var
  LId, LPath: String;
begin
  Need((ABody <> nil) and (ABody.Find('style_id') <> nil) and
    (ABody.Find('style_id').JSONType = jtString), 'Choose a saved style to remove');
  LId := Trim(ABody.Strings['style_id']);
  Need((Length(LId) = 70) and (Copy(LId, 1, 6) = 'style-') and IsDigest(Copy(LId, 7, 64)),
    'Invalid saved style identifier');
  LPath := NativeFilePath(StyleRoot(ACatalogRoot) + LId + '.json');
  Need(FileExists(LPath), 'Saved style does not exist');
  Need(DeleteFile(LPath), 'Could not remove saved style');
  Result := TJSONObject.Create(['format', 'pythian.studio.style.delete.v1',
    'deleted_id', LId, 'deleted', True]);
end;

end.
