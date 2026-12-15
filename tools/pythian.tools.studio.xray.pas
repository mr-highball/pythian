(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.xray;

{$mode delphi}
{$H+}
{$codepage utf8}

interface

uses
  fpjson;

{ Read-only diagnostic X-Ray for any Studio instrumental job (completed, running,
  or failed). Surfaces actual extraction evidence, hold/rest articulation ratios,
  9-provider WFC graph density and bottlenecks, bounded cell-by-cell decoded score
  for Piano Roll display, source/style provenance, and parent lineage. }
function ReadStudioJobXRay(const ACatalogRoot, AJobId: String): TJSONObject;
{ Builds detached source/clip/style/fit provenance metadata for any job by
  inspecting its results, request snapshot, parent chain, and optional operator
  metadata checkpoint (operator-meta.json). Never mutates immutable receipts. }
function ReadStudioJobProvenance(const ACatalogRoot, AJobId: String): TJSONObject;
{ Persists operator style-fit assessment (fit_rating, style_label, fit_note)
  beside a Studio job in operator-meta.json without altering audio/job receipts
  or triggering retraining. Returns updated provenance. }
function SaveStudioJobMeta(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
{ Removes 1..128 completed/failed/cancelled Studio jobs from Stage and custom
  albums by marking operator-meta.json removed=true while preserving immutable
  job receipts for any surviving child lineage. Refuses active running/queued jobs. }
function DeleteStudioJobs(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
{ Reads operator-created custom album groupings from studio/albums.json. }
function ReadStudioAlbums(const ACatalogRoot: String): TJSONObject;
{ Validates and persists operator-created custom albums in studio/albums.json
  without mutating any job receipts or triggering retraining. }
function SaveStudioAlbums(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
{ Attaches provenance metadata to instrumental rows in a ListStudioJobs report. }
procedure EnrichStudioJobsWithProvenance(const ACatalogRoot: String;
  const AJobsReport: TJSONObject);

implementation

uses
  Classes,
  SysUtils,
  DateUtils,
  Math,
  StrUtils,
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  pythian.audio,
  pythian.text,
  pythian.chord,
  pythian.percussion,
  pythian.phys.drum.types,
  pythian.music.articulation, pythian.music.decisions,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.hook.compare,
  pythian.tools.studio.mastering;

const
  CMaxPreviewCells = 512;

function FormatSliceTime(const ASec: Int64): String;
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

procedure AppendUniqueTag(const AArr: TJSONArray; const ATag: String);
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

function ExtractShortFileLabel(const ATitle: String): String;
var
  P: Integer;
begin
  Result := Trim(ATitle);
  P := LastDelimiter('/', Result);
  if P > 0 then
    Result := Trim(Copy(Result, P + 1, Length(Result)));
end;

function InferStyleFromTitle(const ATitle: String): String;
var
  P: Integer;
begin
  Result := '';
  P := Pos('/', ATitle);
  if P > 1 then
    Result := Trim(Copy(ATitle, 1, P - 1));
end;

function ReadOperatorMeta(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LPath: String;
begin
  Result := nil;
  try
    LPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'operator-meta.json';
    if FileExists(LPath) then
      Result := ReadStudioJSON(LPath);
  except
    FreeAndNil(Result);
  end;
end;

function FileLastWriteUtcMs(const APath: String): Int64;
begin
  Result := StudioFileLastWriteUtcMs(APath);
end;

procedure ReadJobCreatedUtc(const ACatalogRoot, AJobId: String;
  out ACreatedMs: Int64; out ACreatedIso: String);
var
  LUtcDt: TDateTime;
begin
  ACreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, AJobId);
  ACreatedIso := '';
  if ACreatedMs > 0 then
  begin
    LUtcDt := UnixToDateTime(ACreatedMs div 1000, True);
    ACreatedIso := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', LUtcDt);
  end;
end;

function ReadStudioJobProvenance(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LCurId, LNextId, LSourceTitle, LClipId, LStyleName, LCustomStyle: String;
  LFitRating, LFitNote, LSliceLabel, LStoredSliceLabel, LFallbackTitle, LFallbackClipId: String;
  LDisplayTitle, LKind, LCreatedIso, LStyleBlendSummary, LFeelSummary: String;
  LParentJobId, LReplaySourceJobId, LVariantSummary: String;
  LOpenMicSessionId, LOpenMicQuality, LOpenMicMaster: String;
  LIsChildRender: Boolean;
  LStartSec, LEndSec, LFallbackStartSec, LFallbackEndSec, LRate, LDurMs, LDurSec, LBpm, LMinBpm, LMaxBpm, LCreatedMs: Int64;
  LHops, I, J, K, LLearnedBarCount, LMinedMotifCount: Integer;
  LCurJob, LCurReq, LCurRes, LOpMeta, LSrcObj, LPlItem, LOrigRef, LStyleSrc, LStyleProv, LProdObj, LPhraseObj, LOpenMicObj: TJSONObject;
  LTags, LInsts, LAudSrcs, LClips, LCls: TJSONArray;
  LHasSlice, LIsWholeTrack, LHasAuthoritativeExtent, LFallbackHasSlice, LIsStyleBlend, LHasTempoVar, LLearnedFromCorpus: Boolean;
  function PickParent(const Rq, Rs: TJSONObject; const Excl: String): String;
  begin
    Result := '';
    if Rq <> nil then
    begin
      Result := Rq.Get('replay_source_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
      Result := Rq.Get('parent_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
    end;
    if Rs <> nil then
    begin
      Result := Rs.Get('replay_source_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
      Result := Rs.Get('parent_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
      if (Rs.Find('before') <> nil) and (Rs.Find('before').JSONType = jtObject) then
      begin
        Result := Rs.Objects['before'].Get('job_id', '');
        if (Result <> '') and (Result <> Excl) then Exit;
      end;
      if (Rs.Find('style_source') <> nil) and (Rs.Find('style_source').JSONType = jtObject) then
      begin
        Result := Rs.Objects['style_source'].Get('source_job_id', '');
        if (Result <> '') and (Result <> Excl) then Exit;
      end;
    end;
    if (Rq <> nil) and (Rq.Find('style_source') <> nil) and
      (Rq.Find('style_source').JSONType = jtObject) then
    begin
      Result := Rq.Objects['style_source'].Get('source_job_id', '');
      if (Result <> '') and (Result <> Excl) then Exit;
    end;
    Result := '';
  end;
begin
  Result := TJSONObject.Create;
  LTags := TJSONArray.Create;
  LInsts := TJSONArray.Create;
  LSourceTitle := '';
  LClipId := '';
  LStyleName := '';
  LCustomStyle := '';
  LFitRating := 'unreviewed';
  LFitNote := '';
  LKind := '';
  LStoredSliceLabel := '';
  LFallbackTitle := '';
  LFallbackClipId := '';
  LStartSec := -1;
  LEndSec := -1;
  LFallbackStartSec := -1;
  LFallbackEndSec := -1;
  LDurMs := 0;
  LDurSec := 0;
  LBpm := 0;
  LMinBpm := 0;
  LMaxBpm := 0;
  LHasTempoVar := False;
  LIsWholeTrack := False;
  LHasAuthoritativeExtent := False;
  LFallbackHasSlice := False;
  LFeelSummary := '';
  LLearnedFromCorpus := False;
  LLearnedBarCount := 0;
  LMinedMotifCount := 0;
  LHasSlice := False;
  LIsStyleBlend := False;
  LStyleBlendSummary := '';
  LParentJobId := '';
  LReplaySourceJobId := '';
  LVariantSummary := '';
  LOpenMicSessionId := '';
  LOpenMicQuality := '';
  LOpenMicMaster := '';
  LIsChildRender := False;

  // Read operator metadata saved on this job
  LOpMeta := ReadOperatorMeta(ACatalogRoot, AJobId);
  try
    if LOpMeta <> nil then
    begin
      LFitRating := LOpMeta.Get('fit_rating', 'unreviewed');
      LCustomStyle := Trim(LOpMeta.Get('style_label', ''));
      LFitNote := Trim(LOpMeta.Get('fit_note', ''));
    end;
  finally
    LOpMeta.Free;
  end;

  LCurId := AJobId;
  for LHops := 0 to 7 do
  begin
    if LCurId = '' then Break;
    LCurJob := nil;
    LCurReq := nil;
    LCurRes := nil;
    try
      try LCurJob := ReadStudioJob(ACatalogRoot, LCurId); except LCurJob := nil; end;
      try LCurReq := ReadStudioJobRequest(ACatalogRoot, LCurId); except LCurReq := nil; end;
      if (LCurJob <> nil) and (LCurJob.Find('results') <> nil) and
        (LCurJob.Find('results').JSONType = jtObject) then
        LCurRes := LCurJob.Objects['results'];

      if LHops = 0 then
      begin
        if LCurJob <> nil then LKind := LCurJob.Get('kind', '');
        LIsChildRender := (LKind = 'instrumental_reperform') or (LKind = 'instrumental_regenerate');
        if LCurRes <> nil then
        begin
          LParentJobId := Trim(LCurRes.Get('parent_job_id', ''));
          LReplaySourceJobId := Trim(LCurRes.Get('replay_source_job_id', ''));
          LVariantSummary := Trim(LCurRes.Get('variant_summary', ''));
        end;
        if (LParentJobId = '') and (LCurReq <> nil) then
          LParentJobId := Trim(LCurReq.Get('parent_job_id', ''));
        if (LReplaySourceJobId = '') and (LCurReq <> nil) then
          LReplaySourceJobId := Trim(LCurReq.Get('replay_source_job_id', ''));
        if (LVariantSummary = '') and (LCurReq <> nil) then
        begin
          LVariantSummary := Trim(LCurReq.Get('variant_label', ''));
          if (LVariantSummary = '') and (LCurReq.Find('inpaint_meta') <> nil) and
             (LCurReq.Find('inpaint_meta').JSONType = jtObject) then
            LVariantSummary := Trim(LCurReq.Objects['inpaint_meta'].Get('label', ''));
        end;
        if (LVariantSummary = '') and LIsChildRender then
        begin
          if LKind = 'instrumental_regenerate' then LVariantSummary := 'Passage Edit'
          else LVariantSummary := 'Re-Render WAV';
        end;
        if (LCurRes <> nil) and (LCurRes.Find('style_blend') <> nil) and
           (LCurRes.Find('style_blend').JSONType = jtObject) and
           LCurRes.Objects['style_blend'].Get('applied', False) then
        begin
          LIsStyleBlend := True;
          LStyleBlendSummary := Trim(LCurRes.Objects['style_blend'].Get('donor_summary', ''));
        end;
        LDurMs := ExtractStudioJobDurationMs(LCurRes, LCurReq);
        if (LCurRes <> nil) and (LCurRes.Find('settings') <> nil) and
          (LCurRes.Find('settings').JSONType = jtObject) then
        begin
          LBpm := LCurRes.Objects['settings'].Get('tempo_bpm', 0);
          if LCurRes.Objects['settings'].Find('instruments') <> nil then
            for I := 0 to LCurRes.Objects['settings'].Arrays['instruments'].Count - 1 do
              LInsts.Add(LCurRes.Objects['settings'].Arrays['instruments'].Strings[I]);
        end;
        if (LCurRes <> nil) and (LCurRes.Find('production_graph') <> nil) and
          (LCurRes.Find('production_graph').JSONType = jtObject) then
        begin
          LProdObj := LCurRes.Objects['production_graph'];
          LLearnedFromCorpus := LProdObj.Get('learned_from_corpus', False);
          LLearnedBarCount := LProdObj.Get('learned_bar_count', 0);
          LHasTempoVar := LProdObj.Get('has_tempo_variation', False);
          LMinBpm := LProdObj.Get('min_bpm', Int64(0));
          LMaxBpm := LProdObj.Get('max_bpm', Int64(0));
          LFeelSummary := Trim(LProdObj.Get('feel_summary', ''));
        end;
        if (LCurRes <> nil) and (LCurRes.Find('phrase_graph') <> nil) and
          (LCurRes.Find('phrase_graph').JSONType = jtObject) then
        begin
          LPhraseObj := LCurRes.Objects['phrase_graph'];
          if LPhraseObj.Get('learned_from_corpus', False) then
            LLearnedFromCorpus := True;
          LMinedMotifCount := LPhraseObj.Get('mined_motif_count', 0);
        end;
        if LDurMs > 0 then
          LDurSec := Round(ToFloat64(LDurMs) / 1000.0);
      end;

      // Open Mic published jam lineage (works for direct publish AND child re-renders/inpaints)
      if (LCurReq <> nil) and (LOpenMicSessionId = '') then
        LOpenMicSessionId := Trim(LCurReq.Get('openmic_session_id', ''));
      if (LCurRes <> nil) and (LCurRes.Find('openmic_lineage') <> nil) and
        (LCurRes.Find('openmic_lineage').JSONType = jtObject) then
      begin
        LOpenMicObj := LCurRes.Objects['openmic_lineage'];
        if LOpenMicSessionId = '' then
          LOpenMicSessionId := Trim(LOpenMicObj.Get('session_id', ''));
        if LOpenMicQuality = '' then
          LOpenMicQuality := Trim(LOpenMicObj.Get('publish_quality', ''));
        if LOpenMicMaster = '' then
          LOpenMicMaster := Trim(LOpenMicObj.Get('master_preset', ''));
      end;
      if LOpenMicSessionId <> '' then
      begin
        if (LSourceTitle = '') and (LCurRes <> nil) then
          LSourceTitle := Trim(LCurRes.Get('title', ''));
        if (LSourceTitle = '') and (LCurReq <> nil) then
          LSourceTitle := Trim(LCurReq.Get('title', ''));
        if (LSourceTitle = '') and (LCurReq <> nil) then
          LSourceTitle := Trim(LCurReq.Get('source_name', ''));
        if LStyleName = '' then
          LStyleName := 'Open Mic';
        AppendUniqueTag(LTags, 'Open Mic');
        if not LHasAuthoritativeExtent then
        begin
          if (LOpenMicQuality <> '') and (LOpenMicMaster <> '') then
            LStoredSliceLabel := 'Open Mic: ' + LOpenMicQuality + ' / ' + LOpenMicMaster
          else if LOpenMicQuality <> '' then
            LStoredSliceLabel := 'Open Mic: ' + LOpenMicQuality
          else
            LStoredSliceLabel := 'Open Mic Jam';
          LHasAuthoritativeExtent := True;
        end;
      end;

      // Saved style / blend source
      LStyleSrc := nil;
      if (LCurRes <> nil) and (LCurRes.Find('style_source') <> nil) and
        (LCurRes.Find('style_source').JSONType = jtObject) then
        LStyleSrc := LCurRes.Objects['style_source']
      else if (LCurReq <> nil) and (LCurReq.Find('style_source') <> nil) and
        (LCurReq.Find('style_source').JSONType = jtObject) then
        LStyleSrc := LCurReq.Objects['style_source'];
      if LStyleSrc <> nil then
      begin
        if LStyleName = '' then
          LStyleName := Trim(LStyleSrc.Get('name', ''));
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
                AppendUniqueTag(LTags, LStyleProv.Arrays['style_tags'].Strings[I]);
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
        if (LStyleSrc.Find('parents') <> nil) and (LStyleSrc.Find('parents').JSONType = jtArray) then
        begin
          for I := 0 to LStyleSrc.Arrays['parents'].Count - 1 do
            if LStyleSrc.Arrays['parents'][I].JSONType = jtObject then
              AppendUniqueTag(LTags, LStyleSrc.Arrays['parents'].Objects[I].Get('name', ''));
        end;
      end;

      // Playlist learning sources (exact clip ranges & classifications!)
      if (LCurRes <> nil) and (LCurRes.Find('playlist_learning') <> nil) and
        (LCurRes.Find('playlist_learning').JSONType = jtObject) then
      begin
        if (LCurRes.Objects['playlist_learning'].Find('classification_selection') <> nil) and
          (LCurRes.Objects['playlist_learning'].Objects['classification_selection'].Find('label') <> nil) then
          AppendUniqueTag(LTags, LCurRes.Objects['playlist_learning'].Objects['classification_selection'].Get('label', ''));

        if LCurRes.Objects['playlist_learning'].Find('audio_sources') <> nil then
        begin
          LAudSrcs := LCurRes.Objects['playlist_learning'].Arrays['audio_sources'];
          for I := 0 to LAudSrcs.Count - 1 do
          begin
            if LAudSrcs[I].JSONType <> jtObject then Continue;
            LSrcObj := LAudSrcs.Objects[I];
            if (LSrcObj.Find('playlist_item') <> nil) and (LSrcObj.Find('playlist_item').JSONType = jtObject) then
            begin
              LPlItem := LSrcObj.Objects['playlist_item'];
              if LSourceTitle = '' then
                LSourceTitle := Trim(LPlItem.Get('title', ''));
              if LPlItem.Find('classifications') <> nil then
              begin
                LCls := LPlItem.Arrays['classifications'];
                for J := 0 to LCls.Count - 1 do
                  AppendUniqueTag(LTags, LCls.Strings[J]);
              end;
              if (not LHasAuthoritativeExtent) and (LPlItem.Get('extent', '') = 'whole') then
              begin
                LIsWholeTrack := True;
                LHasAuthoritativeExtent := True;
                LRate := Max(1, LPlItem.Get('sample_rate', 48000));
                if LPlItem.Get('frame_count', Int64(0)) > 0 then
                begin
                  LStartSec := 0;
                  LEndSec := LPlItem.Get('frame_count', Int64(0)) div LRate;
                end;
              end
              else if (not LHasAuthoritativeExtent) and (LPlItem.Find('clips') <> nil) then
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
                    if LClips.Objects[J].Find('classifications') <> nil then
                      for K := 0 to LClips.Objects[J].Arrays['classifications'].Count - 1 do
                        AppendUniqueTag(LTags, LClips.Objects[J].Arrays['classifications'].Strings[K]);
                    Break;
                  end;
              end;
            end;
            if (LClipId = '') and (LSrcObj.Find('clip_receipt') <> nil) and
              (LSrcObj.Find('clip_receipt').JSONType = jtObject) then
              LClipId := LSrcObj.Objects['clip_receipt'].Get('clip_id', '');
          end;
        end;
      end;

      // Deferred fallback: original_reference receipt (never overrides parent whole-track extent)
      if (LCurRes <> nil) and (LCurRes.Find('original_reference') <> nil) and
        (LCurRes.Find('original_reference').JSONType = jtObject) then
      begin
        LOrigRef := LCurRes.Objects['original_reference'];
        if LFallbackTitle = '' then
          LFallbackTitle := Trim(LOrigRef.Get('title', ''));
        if LFallbackClipId = '' then
          LFallbackClipId := LOrigRef.Get('clip_id', '');
        if not LFallbackHasSlice then
        begin
          if (LOrigRef.Find('parent') <> nil) and (LOrigRef.Find('parent').JSONType = jtObject) then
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

      // Also check request.project_snapshot.playlist for queued/running/failed jobs
      if (LCurReq <> nil) and (LCurReq.Find('project_snapshot') <> nil) and
        (LCurReq.Objects['project_snapshot'].Find('playlist') <> nil) and
        (LCurReq.Objects['project_snapshot'].Objects['playlist'].Find('items') <> nil) then
      begin
        LAudSrcs := LCurReq.Objects['project_snapshot'].Objects['playlist'].Arrays['items'];
        for I := 0 to LAudSrcs.Count - 1 do
        begin
          if LAudSrcs[I].JSONType <> jtObject then Continue;
          LPlItem := LAudSrcs.Objects[I];
          if LSourceTitle = '' then
            LSourceTitle := Trim(LPlItem.Get('title', ''));
          if LPlItem.Find('classifications') <> nil then
            for J := 0 to LPlItem.Arrays['classifications'].Count - 1 do
              AppendUniqueTag(LTags, LPlItem.Arrays['classifications'].Strings[J]);
          if (not LHasAuthoritativeExtent) and (LPlItem.Get('extent', '') = 'whole') then
          begin
            LIsWholeTrack := True;
            LHasAuthoritativeExtent := True;
            LRate := Max(1, LPlItem.Get('sample_rate', 48000));
            if LPlItem.Get('frame_count', Int64(0)) > 0 then
            begin
              LStartSec := 0;
              LEndSec := LPlItem.Get('frame_count', Int64(0)) div LRate;
            end;
          end
          else if (not LHasAuthoritativeExtent) and (LPlItem.Find('clips') <> nil) and
            (LPlItem.Find('clips').JSONType = jtArray) then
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
                if LClips.Objects[J].Find('classifications') <> nil then
                  for K := 0 to LClips.Objects[J].Arrays['classifications'].Count - 1 do
                    AppendUniqueTag(LTags, LClips.Objects[J].Arrays['classifications'].Strings[K]);
                Break;
              end;
          end;
        end;
      end;

      LNextId := PickParent(LCurReq, LCurRes, LCurId);
      LCurId := LNextId;
      if (LSourceTitle <> '') and LHasAuthoritativeExtent and (LTags.Count > 0) then
        Break;
    finally
      LCurJob.Free;
      LCurReq.Free;
    end;
  end;

  if (LSourceTitle = '') and (LFallbackTitle <> '') then
    LSourceTitle := LFallbackTitle;
  if (LClipId = '') and (LFallbackClipId <> '') then
    LClipId := LFallbackClipId;
  if (not LHasAuthoritativeExtent) and LFallbackHasSlice then
  begin
    LStartSec := LFallbackStartSec;
    LEndSec := LFallbackEndSec;
    LHasSlice := True;
  end;

  if (LTags.Count = 0) and (LSourceTitle <> '') then
    AppendUniqueTag(LTags, InferStyleFromTitle(LSourceTitle));
  if LCustomStyle <> '' then
  begin
    LStyleName := LCustomStyle;
    AppendUniqueTag(LTags, LCustomStyle);
  end
  else if (LStyleName = '') and (LTags.Count > 0) then
    LStyleName := LTags.Strings[0];

  if LHasSlice then
    LSliceLabel := FormatSliceTime(LStartSec) + '-' + FormatSliceTime(LEndSec)
  else if LIsWholeTrack then
    LSliceLabel := 'Full Track'
  else if LStoredSliceLabel <> '' then
    LSliceLabel := LStoredSliceLabel
  else
    LSliceLabel := '';

  LDisplayTitle := '';
  if LStyleName <> '' then
    LDisplayTitle := '[' + LStyleName + '] ';
  if LSourceTitle <> '' then
    LDisplayTitle := LDisplayTitle + ExtractShortFileLabel(LSourceTitle)
  else if LKind <> '' then
    LDisplayTitle := LDisplayTitle + LKind
  else
    LDisplayTitle := LDisplayTitle + AJobId;
  if LSliceLabel <> '' then
    LDisplayTitle := LDisplayTitle + ' (' + LSliceLabel + ')';
  if LHasTempoVar and (LMinBpm > 0) and (LMaxBpm > LMinBpm) then
    LDisplayTitle := LDisplayTitle + ' - ' + IntToStr(LMinBpm) + '-' + IntToStr(LMaxBpm) + ' BPM'
  else if LBpm > 0 then
    LDisplayTitle := LDisplayTitle + ' - ' + IntToStr(LBpm) + ' BPM';

  ReadJobCreatedUtc(ACatalogRoot, AJobId, LCreatedMs, LCreatedIso);

  Result.Add('format', 'pythian.studio.job.provenance.v1');
  Result.Add('job_id', AJobId);
  Result.Add('created_at_ms', LCreatedMs);
  Result.Add('created_at_iso', LCreatedIso);
  Result.Add('source_title', LSourceTitle);
  Result.Add('source_clip_id', LClipId);
  Result.Add('slice_start_sec', LStartSec);
  Result.Add('slice_end_sec', LEndSec);
  Result.Add('slice_label', LSliceLabel);
  Result.Add('style_name', LStyleName);
  Result.Add('style_tags', LTags);
  Result.Add('tempo_bpm', LBpm);
  Result.Add('min_bpm', LMinBpm);
  Result.Add('max_bpm', LMaxBpm);
  Result.Add('has_tempo_variation', LHasTempoVar);
  Result.Add('feel_summary', LFeelSummary);
  Result.Add('learned_from_corpus', LLearnedFromCorpus);
  Result.Add('learned_bar_count', LLearnedBarCount);
  Result.Add('mined_motif_count', LMinedMotifCount);
  Result.Add('duration_ms', LDurMs);
  Result.Add('duration_sec', LDurSec);
  Result.Add('instruments', LInsts);
  Result.Add('fit_rating', LFitRating);
  Result.Add('fit_note', LFitNote);
  Result.Add('is_style_blend', LIsStyleBlend);
  Result.Add('style_blend_summary', LStyleBlendSummary);
  Result.Add('job_kind', LKind);
  Result.Add('is_child_render', LIsChildRender);
  Result.Add('parent_job_id', LParentJobId);
  Result.Add('replay_source_job_id', LReplaySourceJobId);
  Result.Add('variant_summary', LVariantSummary);
  Result.Add('openmic_session_id', LOpenMicSessionId);
  if LSourceTitle <> '' then
    Result.Add('short_title', ExtractShortFileLabel(LSourceTitle))
  else if LStyleName <> '' then
    Result.Add('short_title', LStyleName)
  else if LKind <> '' then
    Result.Add('short_title', LKind)
  else
    Result.Add('short_title', AJobId);
  Result.Add('display_title', LDisplayTitle);
end;

function SaveStudioJobMeta(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LFitRating, LStyleLabel, LFitNote, LPath: String;
  LMeta: TJSONObject;
begin
  if ABody = nil then
    raise EAudio.Create('Job metadata payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  if LJobId = '' then
    raise EAudio.Create('Job identifier is required');
  LPath := StudioJobDirectory(ACatalogRoot, LJobId);
  if not FileExists(LPath + PathDelim + 'request.json') then
    raise EAudio.Create('Job does not exist in catalog');

  LFitRating := LowerCase(Trim(ABody.Get('fit_rating', 'unreviewed')));
  if (LFitRating <> 'unreviewed') and (LFitRating <> 'fits') and
    (LFitRating <> 'close') and (LFitRating <> 'miss') then
    raise EAudio.Create('Fit rating must be unreviewed, fits, close, or miss');

  LStyleLabel := Trim(ABody.Get('style_label', ''));
  if Length(LStyleLabel) > 80 then
    raise EAudio.Create('Style label exceeds 80 characters');
  if LStyleLabel <> '' then
    ValidateScalarText(LStyleLabel, 80, False);

  LFitNote := Trim(ABody.Get('fit_note', ''));
  if Length(LFitNote) > 512 then
    raise EAudio.Create('Fit note exceeds 512 characters');
  if LFitNote <> '' then
    ValidateScalarText(LFitNote, 512, True);

  LMeta := TJSONObject.Create;
  try
    LMeta.Add('format', 'pythian.studio.job.meta.v1');
    LMeta.Add('job_id', LJobId);
    LMeta.Add('fit_rating', LFitRating);
    LMeta.Add('style_label', LStyleLabel);
    LMeta.Add('fit_note', LFitNote);
    ReplaceStudioJSON(LPath + PathDelim + 'operator-meta.json', LMeta);
  finally
    LMeta.Free;
  end;
  if FileExists(LPath + PathDelim + 'provenance-cache.json') then
    SysUtils.DeleteFile(LPath + PathDelim + 'provenance-cache.json');
  TouchStudioJobsListingStamp(ACatalogRoot);
  Result := ReadStudioJobProvenance(ACatalogRoot, LJobId);
end;

function DeleteStudioJobs(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LIds: TStringList;
  LArr: TJSONArray;
  LJobId, LPath, LStatus: String;
  LJob, LExisting, LMeta, LAlbums, LAlbObj, LOutAlb: TJSONObject;
  LRemovedArr, LJobsArr, LNewJobsArr: TJSONArray;
  LChangedAlbums: Boolean;
  I, J: Integer;
begin
  if ABody = nil then
    raise EAudio.Create('Job removal payload is required');
  LIds := TStringList.Create;
  LIds.Sorted := True;
  LIds.Duplicates := dupIgnore;
  try
    if (ABody.Find('job_id') <> nil) and (ABody.Find('job_id').JSONType = jtString) then
    begin
      LJobId := Trim(ABody.Strings['job_id']);
      if LJobId <> '' then LIds.Add(LJobId);
    end;
    if (ABody.Find('job_ids') <> nil) and (ABody.Find('job_ids').JSONType = jtArray) then
    begin
      LArr := ABody.Arrays['job_ids'];
      if LArr.Count > 128 then
        raise EAudio.Create('Cannot remove more than 128 tracks in one request');
      for I := 0 to LArr.Count - 1 do
        if LArr[I].JSONType = jtString then
        begin
          LJobId := Trim(LArr.Strings[I]);
          if LJobId <> '' then LIds.Add(LJobId);
        end;
    end;
    if LIds.Count = 0 then
      raise EAudio.Create('Choose at least one track to remove');

    LRemovedArr := TJSONArray.Create;
    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.studio.job.delete.v1');
    Result.Add('removed', LRemovedArr);
    try
      for I := 0 to LIds.Count - 1 do
      begin
        LJobId := LIds[I];
        LPath := StudioJobDirectory(ACatalogRoot, LJobId);
        if not FileExists(LPath + PathDelim + 'request.json') then Continue;
        LJob := ReadStudioJob(ACatalogRoot, LJobId);
        try
          LStatus := LJob.Get('status', '');
          if (LStatus = 'running') or (LStatus = 'queued') then
            raise EAudio.Create('Cancel active track "' + LJobId + '" before removing it');
        finally
          LJob.Free;
        end;
        LExisting := ReadOperatorMeta(ACatalogRoot, LJobId);
        LMeta := TJSONObject.Create;
        try
          LMeta.Add('format', 'pythian.studio.job.meta.v1');
          LMeta.Add('job_id', LJobId);
          if LExisting <> nil then
          begin
            LMeta.Add('fit_rating', LExisting.Get('fit_rating', 'unreviewed'));
            LMeta.Add('style_label', LExisting.Get('style_label', ''));
            LMeta.Add('fit_note', LExisting.Get('fit_note', ''));
          end
          else
          begin
            LMeta.Add('fit_rating', 'unreviewed');
            LMeta.Add('style_label', '');
            LMeta.Add('fit_note', '');
          end;
          LMeta.Add('removed', True);
          ReplaceStudioJSON(LPath + PathDelim + 'operator-meta.json', LMeta);
          LRemovedArr.Add(LJobId);
        finally
          LMeta.Free;
          LExisting.Free;
        end;
      end;

      { Clean removed track IDs out of any saved custom albums }
      if LRemovedArr.Count > 0 then
      begin
        LAlbums := ReadStudioAlbums(ACatalogRoot);
        try
          LChangedAlbums := False;
          LArr := LAlbums.Arrays['albums'];
          for I := 0 to LArr.Count - 1 do
          begin
            if LArr[I].JSONType <> jtObject then Continue;
            LAlbObj := LArr.Objects[I];
            if (LAlbObj.Find('job_ids') = nil) or (LAlbObj.Find('job_ids').JSONType <> jtArray) then Continue;
            LJobsArr := LAlbObj.Arrays['job_ids'];
            LNewJobsArr := TJSONArray.Create;
            for J := 0 to LJobsArr.Count - 1 do
            begin
              if LJobsArr[J].JSONType <> jtString then Continue;
              if LIds.IndexOf(LJobsArr.Strings[J]) >= 0 then
                LChangedAlbums := True
              else
                LNewJobsArr.Add(LJobsArr.Strings[J]);
            end;
            LAlbObj.Elements['job_ids'] := LNewJobsArr;
          end;
          if LChangedAlbums then
          begin
            LOutAlb := SaveStudioAlbums(ACatalogRoot, LAlbums);
            LOutAlb.Free;
          end;
        finally
          LAlbums.Free;
        end;
      end;

      TouchStudioJobsListingStamp(ACatalogRoot);
      Result.Add('removed_count', LRemovedArr.Count);
    except
      FreeAndNil(Result);
      raise;
    end;
  finally
    LIds.Free;
  end;
end;

function StudioAlbumsPath(const ACatalogRoot: String): String;
begin
  Result := ACatalogRoot + PathDelim + 'studio' + PathDelim + 'albums.json';
end;

function IsSafeAlbumId(const AId: String): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := (Length(AId) >= 1) and (Length(AId) <= 64);
  if not Result then Exit;
  for I := 1 to Length(AId) do
  begin
    C := AId[I];
    if not (((C >= 'a') and (C <= 'z')) or ((C >= 'A') and (C <= 'Z')) or
      ((C >= '0') and (C <= '9')) or (C = '-') or (C = '_')) then
      Exit(False);
  end;
end;

function ReadStudioAlbums(const ACatalogRoot: String): TJSONObject;
var
  LPath: String;
  LRaw: TJSONObject;
begin
  LPath := StudioAlbumsPath(ACatalogRoot);
  if FileExists(LPath) then
  begin
    try
      LRaw := ReadStudioJSON(LPath);
      if (LRaw <> nil) and (LRaw.Find('albums') <> nil) and
        (LRaw.Find('albums').JSONType = jtArray) then
        Exit(LRaw);
      LRaw.Free;
    except
    end;
  end;
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.albums.v1');
  Result.Add('albums', TJSONArray.Create);
end;

function SaveStudioAlbums(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
const
  CMaxAlbums = 256;
  CMaxAlbumTracks = 4096;
var
  LInArr, LOutArr, LInJobs, LOutJobs: TJSONArray;
  LInAlb, LOutAlb, LDoc: TJSONObject;
  LId, LName, LDesc, LJobId: String;
  LSeenAlb, LSeenJob: TStringList;
  I, J: Integer;
begin
  if (ABody = nil) or (ABody.Find('albums') = nil) or
    (ABody.Find('albums').JSONType <> jtArray) then
    raise EAudio.Create('Albums payload requires an albums array');
  LInArr := ABody.Arrays['albums'];
  if LInArr.Count > CMaxAlbums then
    raise EAudio.Create('Custom albums exceed the maximum of 64 albums');

  LDoc := TJSONObject.Create;
  LOutArr := TJSONArray.Create;
  LDoc.Add('format', 'pythian.studio.albums.v1');
  LDoc.Add('albums', LOutArr);
  LSeenAlb := TStringList.Create;
  LSeenAlb.Sorted := True;
  LSeenAlb.Duplicates := dupIgnore;
  try
    for I := 0 to LInArr.Count - 1 do
    begin
      if LInArr[I].JSONType <> jtObject then
        raise EAudio.Create('Each custom album entry must be an object');
      LInAlb := LInArr.Objects[I];
      LId := Trim(LInAlb.Get('id', ''));
      if not IsSafeAlbumId(LId) then
        raise EAudio.Create('Custom album identifier must be 1..64 ASCII letters, digits, - or _');
      if LSeenAlb.IndexOf(LowerCase(LId)) >= 0 then
        raise EAudio.Create('Duplicate custom album identifier: ' + LId);
      LSeenAlb.Add(LowerCase(LId));

      LName := Trim(LInAlb.Get('name', ''));
      if (LName = '') or (Length(LName) > 80) then
        raise EAudio.Create('Custom album name must be 1..80 characters');
      ValidateScalarText(LName, 80, False);

      LDesc := Trim(LInAlb.Get('description', ''));
      if Length(LDesc) > 256 then
        raise EAudio.Create('Custom album description exceeds 256 characters');
      if LDesc <> '' then
        ValidateScalarText(LDesc, 256, True);

      LOutJobs := TJSONArray.Create;
      try
        if (LInAlb.Find('job_ids') <> nil) and (LInAlb.Find('job_ids').JSONType = jtArray) then
        begin
          LInJobs := LInAlb.Arrays['job_ids'];
          if LInJobs.Count > CMaxAlbumTracks then
            raise EAudio.Create('Custom album exceeds the maximum of 256 tracks');
          LSeenJob := TStringList.Create;
          LSeenJob.Sorted := True;
          LSeenJob.Duplicates := dupIgnore;
          try
            for J := 0 to LInJobs.Count - 1 do
            begin
              if LInJobs[J].JSONType <> jtString then Continue;
              LJobId := Trim(LInJobs.Strings[J]);
              if (LJobId = '') or (not IsSafeAlbumId(LJobId)) then Continue;
              if LSeenJob.IndexOf(LJobId) >= 0 then Continue;
              LSeenJob.Add(LJobId);
              LOutJobs.Add(LJobId);
            end;
          finally
            LSeenJob.Free;
          end;
        end;
        LOutAlb := TJSONObject.Create;
        LOutAlb.Add('id', LId);
        LOutAlb.Add('name', LName);
        LOutAlb.Add('description', LDesc);
        LOutAlb.Add('job_ids', LOutJobs);
        LOutJobs := nil;
        LOutArr.Add(LOutAlb);
      finally
        LOutJobs.Free;
      end;
    end;

    ForceDirectories(ACatalogRoot + PathDelim + 'studio');
    ReplaceStudioJSON(StudioAlbumsPath(ACatalogRoot), LDoc);
    Result := ReadStudioAlbums(ACatalogRoot);
  finally
    LSeenAlb.Free;
    LDoc.Free;
  end;
end;

procedure EnrichStudioJobsWithProvenance(const ACatalogRoot: String;
  const AJobsReport: TJSONObject);
var
  LJobs: TJSONArray;
  LRow, LProv, LCached, LCacheDoc, LStreamCk: TJSONObject;
  LKind, LJobId, LStatus, LDir, LCachePath, LMetaPath, LStreamCkPath, LErr, LDetail: String;
  LRev: Integer;
  LMetaStamp, LDurMs, LCreatedMs: Int64;
  I: Integer;
begin
  if (AJobsReport = nil) or (AJobsReport.Find('jobs') = nil) or
    (AJobsReport.Find('jobs').JSONType <> jtArray) then
    Exit;
  LJobs := AJobsReport.Arrays['jobs'];
  for I := 0 to LJobs.Count - 1 do
  begin
    if LJobs[I].JSONType <> jtObject then Continue;
    LRow := LJobs.Objects[I];
    LKind := LRow.Get('kind', '');
    LJobId := LRow.Get('job_id', '');
    if LJobId = '' then Continue;
    LStatus := LRow.Get('status', '');
    { Ensure reliable top-level created_at_ms on every job row }
    if LRow.Get('created_at_ms', Int64(0)) <= 0 then
    begin
      LCreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, LJobId);
      if LCreatedMs > 0 then
      begin
        LRow.Delete('created_at_ms');
        LRow.Add('created_at_ms', LCreatedMs);
      end;
    end;
    { Read-only enrichment for historical failed jobs with empty or legacy generic errors }
    if LStatus = 'failed' then
    begin
      LErr := Trim(LRow.Get('error_message', ''));
      if (LErr = '') or (Pos(LegacyGenericStudioFailureMessage, LErr) = 1) then
      begin
        LDetail := ReadStudioJobFailureDetail(ACatalogRoot, LJobId);
        if LDetail <> '' then
        begin
          LRow.Delete('error_message');
          LRow.Add('error_message', LDetail);
        end;
      end;
    end;
    if not IsStudioInstrumentalJob(LKind) then Continue;
    LRev := LRow.Get('event_revision', 0);
    LDir := StudioJobDirectory(ACatalogRoot, LJobId);
    { Attach lightweight streaming checkpoint status for running jobs }
    if LStatus = 'running' then
    begin
      LStreamCkPath := LDir + PathDelim + 'stream-checkpoint.json';
      if FileExists(LStreamCkPath) then
      begin
        LStreamCk := nil;
        try
          LStreamCk := ReadStudioJSON(LStreamCkPath);
          if LStreamCk <> nil then
            LRow.Add('stream_checkpoint', LStreamCk.Clone);
        except
        end;
        LStreamCk.Free;
      end;
    end;
    LCachePath := LDir + PathDelim + 'provenance-cache.json';
    LMetaPath := LDir + PathDelim + 'operator-meta.json';
    LMetaStamp := FileLastWriteUtcMs(LMetaPath);
    LProv := nil;
    if FileExists(LCachePath) then
    begin
      LCached := nil;
      try
        LCached := ReadStudioJSON(LCachePath);
        if (LCached <> nil) and
          (LCached.Get('format', '') = 'pythian.studio.provenance.cache.v6') and
          (LCached.Get('cache_status', '') = LStatus) and
          (LCached.Get('cache_rev', -1) = LRev) and
          (LCached.Get('cache_meta_ms', Int64(-1)) = LMetaStamp) and
          (LCached.Find('provenance') <> nil) and
          (LCached.Find('provenance').JSONType = jtObject) and
          (LCached.Objects['provenance'].Find('duration_ms') <> nil) and
          ((LStatus <> 'completed') or
           (LCached.Objects['provenance'].Get('duration_ms', Int64(0)) > 0)) then
          LProv := TJSONObject(LCached.Objects['provenance'].Clone);
      except
        LProv := nil;
      end;
      LCached.Free;
    end;
    if LProv = nil then
    begin
      try
        LProv := ReadStudioJobProvenance(ACatalogRoot, LJobId);
        if (LProv <> nil) and ((LStatus = 'completed') or (LStatus = 'failed') or (LStatus = 'cancelled')) then
        begin
          LCacheDoc := TJSONObject.Create;
          try
            LCacheDoc.Add('format', 'pythian.studio.provenance.cache.v6');
            LCacheDoc.Add('cache_status', LStatus);
            LCacheDoc.Add('cache_rev', LRev);
            LCacheDoc.Add('cache_meta_ms', LMetaStamp);
            LCacheDoc.Add('provenance', LProv.Clone);
            ReplaceStudioJSON(LCachePath, LCacheDoc);
          except
          end;
          LCacheDoc.Free;
        end;
      except
        FreeAndNil(LProv);
      end;
    end;
    if LProv <> nil then
    begin
      LDurMs := LProv.Get('duration_ms', Int64(0));
      if (LDurMs > 0) and (LRow.Get('duration_ms', Int64(0)) <= 0) then
      begin
        LRow.Delete('duration_ms');
        LRow.Add('duration_ms', LDurMs);
      end;
      LCreatedMs := LProv.Get('created_at_ms', Int64(0));
      if (LCreatedMs > 0) and (LRow.Get('created_at_ms', Int64(0)) <= 0) then
      begin
        LRow.Delete('created_at_ms');
        LRow.Add('created_at_ms', LCreatedMs);
      end;
      { Attach live non-destructive mastering metadata without busting provenance cache }
      if FileExists(LDir + PathDelim + 'masters.json') then
      begin
        LCached := nil;
        try
          LCached := ReadStudioJobMastersManifest(ACatalogRoot, LJobId);
          if LCached <> nil then
          begin
            if LProv.Find('default_master_id') <> nil then LProv.Delete('default_master_id');
            if LProv.Find('master_count') <> nil then LProv.Delete('master_count');
            LProv.Add('default_master_id', LCached.Get('default_master_id', ''));
            if (LCached.Find('masters') <> nil) and (LCached.Find('masters').JSONType = jtArray) then
              LProv.Add('master_count', LCached.Arrays['masters'].Count)
            else
              LProv.Add('master_count', 0);
          end;
        except
        end;
        LCached.Free;
      end;
      LRow.Add('provenance', LProv);
    end;
  end;
end;

function MidiNoteLabel(const AMidi: Integer): String;
const
  CNames: array[0..11] of String = ('C','C#','D','Eb','E','F','F#','G','Ab','A','Bb','B');
begin
  if (AMidi < 0) or (AMidi > 127) then
    Exit('-');
  Result := CNames[AMidi mod 12] + IntToStr((AMidi div 12) - 1);
end;

function DecodeWfcsToken(const ARaw: String): String;
var
  I, N, V: Integer;
begin
  Result := '';
  N := Length(ARaw);
  I := 1;
  while I <= N do
  begin
    if (ARaw[I] = '%') and (I + 2 <= N) then
    begin
      V := StrToIntDef('$' + Copy(ARaw, I + 1, 2), -1);
      if (V >= 32) and (V <= 126) then
      begin
        Result := Result + Chr(V);
        Inc(I, 3);
        Continue;
      end;
    end;
    Result := Result + ARaw[I];
    Inc(I);
  end;
end;

function HumanizeTokenPreview(const ARaw: String): String;
var
  S: String;
begin
  S := DecodeWfcsToken(ARaw);
  if Pos('wme1:1:', S) = 1 then
    S := Copy(S, 8, Length(S))
  else if Pos('wmhs1:12:', S) = 1 then
    S := 'chord:' + Copy(S, 10, Length(S))
  else if Pos('wmer1:3:', S) = 1 then
    S := 'rhythm:' + Copy(S, 9, Length(S))
  else if Pos('ctx2:2:wme1:3:', S) = 1 then
    S := 'ctx:' + Copy(S, 15, Length(S));
  if Length(S) > 36 then
    S := Copy(S, 1, 33) + '...';
  Result := S;
end;

procedure CountWfcsModelStats(const AModelText: String; out ATokenCount, AStateCount,
  AStartStates, AEndStates: Integer; const ASamples: TJSONArray);
var
  LLines: TStringList;
  I, LComma: Integer;
  S, LTok: String;
  LParts: TStringArray;
begin
  ATokenCount := 0;
  AStateCount := 0;
  AStartStates := 0;
  AEndStates := 0;
  if AModelText = '' then Exit;
  LLines := TStringList.Create;
  try
    LLines.Text := AModelText;
    for I := 0 to LLines.Count - 1 do
    begin
      S := Trim(LLines[I]);
      if Pos('t=', S) = 1 then
      begin
        Inc(ATokenCount);
        if (ASamples <> nil) and (ASamples.Count < 6) then
        begin
          LComma := Pos(',', S);
          if LComma > 2 then
          begin
            LTok := HumanizeTokenPreview(Copy(S, LComma + 1, Length(S)));
            if LTok <> '' then
              ASamples.Add(LTok);
          end;
        end;
      end
      else if Pos('q=', S) = 1 then
      begin
        Inc(AStateCount);
        LParts := SplitString(Copy(S, 3, Length(S)), ',');
        if Length(LParts) >= 4 then
        begin
          if StrToIntDef(LParts[2], 0) > 0 then Inc(AStartStates);
          if StrToIntDef(LParts[3], 0) > 0 then Inc(AEndStates);
        end;
      end;
    end;
  finally
    LLines.Free;
  end;
end;

function FindArtifactJobDir(const ACatalogRoot, AJobId: String;
  const AReq, AResults: TJSONObject; const AFileName: String): String;
var
  LCurId, LNextId, LDir: String;
  LCurReq, LCurJob, LCurRes: TJSONObject;
  LHops: Integer;
  function PickNextParent(const Rq, Rs: TJSONObject; const ExcludeId: String): String;
  begin
    Result := '';
    if Rq <> nil then
    begin
      Result := Rq.Get('replay_source_job_id', '');
      if (Result <> '') and (Result <> ExcludeId) then Exit;
      Result := Rq.Get('parent_job_id', '');
      if (Result <> '') and (Result <> ExcludeId) then Exit;
    end;
    if Rs <> nil then
    begin
      Result := Rs.Get('replay_source_job_id', '');
      if (Result <> '') and (Result <> ExcludeId) then Exit;
      Result := Rs.Get('parent_job_id', '');
      if (Result <> '') and (Result <> ExcludeId) then Exit;
      if (Rs.Find('before') <> nil) and (Rs.Find('before').JSONType = jtObject) then
      begin
        Result := Rs.Objects['before'].Get('job_id', '');
        if (Result <> '') and (Result <> ExcludeId) then Exit;
      end;
    end;
    Result := '';
  end;
begin
  Result := '';
  LCurId := AJobId;
  LCurReq := AReq;
  LCurRes := AResults;
  LCurJob := nil;
  for LHops := 0 to 7 do
  begin
    if LCurId = '' then Break;
    LDir := StudioJobDirectory(ACatalogRoot, LCurId);
    if FileExists(LDir + PathDelim + AFileName) then
    begin
      Result := LDir + PathDelim + AFileName;
      Break;
    end;
    LNextId := PickNextParent(LCurReq, LCurRes, LCurId);
    if LCurJob <> nil then FreeAndNil(LCurJob);
    if (LHops > 0) and (LCurReq <> nil) then FreeAndNil(LCurReq);
    if LNextId = '' then Break;
    LCurId := LNextId;
    LCurReq := nil;
    LCurRes := nil;
    try LCurReq := ReadStudioJobRequest(ACatalogRoot, LCurId); except LCurReq := nil; end;
    try
      LCurJob := ReadStudioJob(ACatalogRoot, LCurId);
      if (LCurJob <> nil) and (LCurJob.Find('results') <> nil) and
        (LCurJob.Find('results').JSONType = jtObject) then
        LCurRes := LCurJob.Objects['results'];
    except
      LCurJob := nil;
    end;
  end;
  if LCurJob <> nil then LCurJob.Free;
  if (LCurReq <> nil) and (LCurReq <> AReq) then LCurReq.Free;
end;

function ReadStudioJobXRay(const ACatalogRoot, AJobId: String): TJSONObject;
const
  CProviderFallbackNames: array[0..8] of String = (
    'harmony', 'rhythm', 'voice:bass', 'voice:harmony', 'voice:lead',
    'musical-context', 'percussion:kick', 'percussion:snare', 'percussion:hat');
  CPartLabels: array[0..5] of String = ('Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat');
var
  LJob, LReq, LResults, LSettings, LMeta, LVocab, LStreamObj, LStyleSrcObj, LTopStyleSrc: TJSONObject;
  LExtract, LGraph, LScore, LProvRow, LPartObj: TJSONObject;
  LProvsArr, LSamplesArr, LCellsArr, LBarFrames, LPlayed, LPartsArr, LSourcesArr: TJSONArray;
  LJournalStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LCellIdx, I, J, K, LRate, LTotTokens, LTotStates, LWeakCount, LSingleCount: Integer;
  LTokCnt, LStateCnt, LStartCnt, LEndCnt, LMinP, LMaxP: Integer;
  LMinPitch, LMaxPitch, LAttackCounts, LHoldCounts, LRestCounts: array[0..5] of Integer;
  LPlayedAttacks: array[0..5] of Integer;
  LTopKeys: array[0..127] of Integer;
  LLeadJoins: Integer;
  LStepFrames: array of Int64;
  LFirstLead: array of SmallInt;
  LDrumSteps: array of array[0..2] of Byte;
  LBackingSteps: array of array[0..1, 0..1] of Byte;
  LBackingRole: Integer;
  LChordReleases: array of array[0..7] of Byte;
  LReleaseRows, LReleaseRow: TJSONArray;
  LPlayedRelease: array[0..2] of Int64;
  LChordActive: Boolean;
  LStep, LBar: Integer;
  LDrumRows, LBackingRows, LLeadRows, LEntries, LJoined: TJSONArray;
  LLeadSummary, LCurves, LToneCurves, LHolds: TJSONObject;
  LLastLeadBar, LHold: Integer;
  LHoldRows, LAttackPitches, LNoteGroup: TJSONArray;
  LLeadBars: array of record
    Attacks, JoinRequests, ToneAttacks: Integer;
    Entries: array of record
      Frame: Int64;
      Velocity: Integer;
      StepIndex: Integer;
      PlayedPitches: array of Integer;
      JoinPrevious: Boolean;
      PitchCents: TMusicPitchCurve;
      ToneHz: TMusicToneCurve;
      Holds: array of record
        Frame: Int64;
        Centers: TMusicToneCurve;
      end;
    end;
  end;
  LPhysical, LDrumModel: TJSONObject;
  LChordHoldPct, LTotalPitchedCells: Integer;
  LTimeFrames, LMusicFrames, LTotalCells: Int64;
  LVocabPath, LStreamPath, LReperfPath, LKey, LHealth, LWeakName, LDiag, LStatus, LErr: String;
  LReperfObj: TJSONObject;
  LModelStr: String;
  LHasOrig, LStyleReady: Boolean;
  LBeforeId, LPlanSha: String;
  { Real rendered mix levels & aux percussion diagnostics }
  LFaderLevels, LEffLevels: array[0..5] of Integer;
  LMixGains, LEffGains: array[0..5] of Double;
  LPartEnabled: array[0..5] of Boolean;
  LMixPartsArr, LEnPartsArr, LProdBarsArr, LAuxKindsArr, LEffLevelsArr: TJSONArray;
  LMixSettingsObj, LProdRefObj, LOrchRefObj, LPerfDecObj, LAuxObj: TJSONObject;
  LAuxConfigured, LAuxTok, LVarSumFallback: String;
  LAuxActiveBars, LAuxTotalBars, LCowbellHits, LRimClaveHits, LShakerTambHits, LAuxTotalHits: Integer;
  LBarShakerTamb: array of Boolean;
  LBarStartsF: array of Int64;
  LPerfStream: TStream;
  LPerfReader: TMusicDecisionReader;
  LPerfChunk: TMusicDecisionChunk;
  LPerfFrame: Int64;
  LBarCur, LHatPitch: Integer;
  LCowbellKey, LRimKey: Integer;
  LHasExactBarFrames, LClockValid, LHasPerformed: Boolean;

  procedure CopyPassageEdit;
  var
    SourceJob, Origin, Edit, Report, Parent, Scope, Saved, Played: TJSONObject;
    SourceId, ParentId, Plan: String;
  begin
    if (LResults = nil) or (LStatus <> 'completed') or
       (LResults.Find('revert_edit') <> nil) then Exit;
    SourceJob := nil;
    try
      Origin := LResults;
      if Origin.Find('note_edit') = nil then
      begin
        { A sound-only replay may find an older generation stream first.
          Follow only its bound score, never an arbitrary ancestor. }
        SourceId := LResults.Get('replay_source_job_id', '');
        Plan := LResults.Get('replay_source_plan_sha256', '');
        if (SourceId = '') or (SourceId = AJobId) or (Length(Plan) <> 64) then Exit;
        try
          SourceJob := ReadStudioJob(ACatalogRoot, SourceId);
        except
          on E: Exception do Exit;
        end;
        if (SourceJob = nil) or (SourceJob.Get('status', '') <> 'completed') or
           not SourceJob.Find('results', Origin) or (Origin.Get('plan_sha256', '') <> Plan) or
           not Origin.Find('decisions', Saved) or not LResults.Find('decisions', Played) or
           (Length(Saved.Get('sha256', '')) <> 64) or
           (Saved.Strings['sha256'] <> Played.Get('sha256', '')) then Exit;
      end;
      if (Origin.Find('revert_edit') <> nil) or not Origin.Find('note_edit', Edit) or
         not Origin.Find('edit_report', Report) or not Origin.Find('before', Parent) then Exit;
      ParentId := Parent.Get('job_id', '');
      Plan := Parent.Get('plan_sha256', '');
      if (ParentId = '') or (Length(Plan) <> 64) or
         (Edit.Get('seed', Int64(0)) <= 0) or (Edit.Get('start_frame', Int64(-1)) < 0) or
         (Edit.Get('end_frame', Int64(0)) <= Edit.Int64s['start_frame']) then Exit;
      Scope := TJSONObject.Create;
      Result.Add('passage_edit', Scope);
      Scope.Add('parent_job_id', ParentId);
      Scope.Add('parent_plan_sha256', Plan);
      Scope.Add('note_edit', Edit.Clone);
      Scope.Add('edit_report', Report.Clone);
    finally
      SourceJob.Free;
    end;
  end;

  procedure CopyPlayerSettings;
  const
    Fields: array[0..5] of String = ('physical_strings', 'physical_quality',
      'physical_drums', 'drum_rig', 'adaptive_timbre_enabled', 'adaptive_timbre_pct');
  var
    Choices, RequestGraph, SavedGraph, Instrumental: TJSONObject;
    V: TJSONData;
    N: Integer;
    Seed: Int64;
  begin
    { The legacy seed field has a display default. Offer reuse only for
      the actual single output, never a guessed seed or an ambiguous set. }
    if (LResults = nil) or (LStatus <> 'completed') then Exit;
    if LResults.Find('lead_pick_clock') is TJSONString then
      Result.Add('lead_pick_clock', LResults.Strings['lead_pick_clock']);
    if (LResults.Find('outputs') <> nil) and (LResults.Arrays['outputs'].Count = 1) then
    begin
      Seed := LResults.Arrays['outputs'].Objects[0].Get('seed', Int64(0));
      if (Seed > 0) and (Seed <= High(Integer)) then Result.Add('take_seed', Seed);
    end;
    RequestGraph := nil;
    SavedGraph := nil;
    if LSettings <> nil then LSettings.Find('multi_graph', SavedGraph);
    if (LReq <> nil) and not LReq.Find('multi_graph', RequestGraph) and
       LReq.Find('instrumental', Instrumental) then
      Instrumental.Find('multi_graph', RequestGraph);
    Choices := TJSONObject.Create;
    try
      for N := Low(Fields) to High(Fields) do
      begin
        V := nil;
        if RequestGraph <> nil then V := RequestGraph.Find(Fields[N]);
        if (V = nil) and (LReq <> nil) then V := LReq.Find(Fields[N]);
        if (V = nil) and (SavedGraph <> nil) then V := SavedGraph.Find(Fields[N]);
        if V <> nil then Choices.Add(Fields[N], V.Clone);
      end;
      if Choices.Count > 0 then
      begin
        Result.Add('player_settings', Choices);
        Choices := nil;
      end;
    finally
      Choices.Free;
    end;
  end;

  { Project the measured fragments against the performed journal. A bar
    can contain chords and subdivisions. Use the first onset of each
    eighth for timing, and only unambiguous single notes for intervals. }
  procedure AddHookComparisons;
  var
    LOpen, LRow, LVariant, LHead, LAnswer, LComparison, LDonor: TJSONObject;
    LPhrases, LBank, LExamples: TJSONData;
    LSteps, LPlanned, LPlayedSteps: TJSONArray;
    P, B, S, LSplit, LEnd, LStart, K, E: Integer;

    function SourceMatches(const AVariant, AExample: TJSONObject): Boolean;
    var
      LSource: TJSONObject;
      LKey: String;
    begin
      if AVariant.Find('source') = nil then Exit(AVariant.Get('kind', '') <> 'backed');
      if not AVariant.Find('source', LSource) then Exit(False);
      for LKey in ['source_id', 'sample_rate', 'first_frame', 'end_frame'] do
        if (LSource.Find(LKey) = nil) or (AExample.Find(LKey) = nil) or
           (LSource.Find(LKey).AsJSON <> AExample.Find(LKey).AsJSON) then Exit(False);
      Result := True;
    end;

    function Fragment(const ASource, ADonor: TJSONObject;
      const AFrom, ATo, AOffset: Integer): TJSONObject;
    var
      LSource, LReference, LNotes: TJSONArray;
      I, LNote, LRef, LPrevious, LPreviousRef, LShared, LMatches, LCompared: Integer;
      LHavePair: Boolean;
      LGroups: TJSONArray;
      V: TJSONData;
      LKey: String;

      { The original head and ending share the assembled opening clock.
        A varied ending takes its subdivisions from the selected example's
        motif at the source offset, never from the original ending. }
      function SubValue(const AField, ABankField: String; const ADefault: Integer): Integer;
      var
        A: TJSONArray;
        D: TJSONData;
      begin
        Result := ADefault;
        if ADonor = nil then D := LSteps.Objects[I].Find(AField)
        else
        begin
          if not ADonor.Find(ABankField, A) or (A.Count <> 16) then Exit;
          D := A.Items[AOffset + I - AFrom];
        end;
        if (D <> nil) and (D.JSONType = jtNumber) and (Abs(D.AsFloat) <= 127) and
           (Frac(D.AsFloat) = 0) then Result := D.AsInteger;
      end;

      procedure AddStrikeGroup(const AFragment: TJSONObject);
      var
        LBar, J, N, LDelta: Integer;
        LHeard, LMeasured: TJSONArray;
      begin
        LBar := B + I div 8;
        if (LBar < 0) or (LBar > High(LLeadBars)) then Exit;
        LHeard := TJSONArray.Create;
        try
          for J := 0 to High(LLeadBars[LBar].Entries) do
            with LLeadBars[LBar].Entries[J] do
              if StepIndex = B * 8 + I then
              begin
                if Length(PlayedPitches) = 1 then LHeard.Add(PlayedPitches[0])
                else LHeard.Add(-1);
              end;
          N := SubValue('sub_count', 'sub_counts', 0);
          if (N > 3) or (LRef < 0) then N := 0;
          if (N < 2) and (LHeard.Count < 2) then Exit;
          if LGroups = nil then
          begin
            LGroups := TJSONArray.Create;
            AFragment.Add('strike_groups', LGroups);
          end;
          LMeasured := TJSONArray.Create;
          LGroups.Add(TJSONObject.Create(['step', I, 'reference', LMeasured, 'performed', LHeard]));
          LHeard := nil;
          if LRef >= 0 then LMeasured.Add(LRef);
          for J := 1 to N - 1 do
          begin
            LDelta := SubValue('sub_delta_' + IntToStr(J), 'sub_delta' + IntToStr(J), 256);
            if (LRef + LDelta >= 0) and (LRef + LDelta <= 127) then LMeasured.Add(LRef + LDelta)
            else LMeasured.Add(-1);
          end;
        finally
          LHeard.Free;
        end;
      end;

    begin
      Result := nil;
      if (AOffset < 0) or (AOffset > 16 - (ATo - AFrom)) or
         not ASource.Find('lead_attacks', LSource) or (LSource.Count <> 16) then Exit;
      for I := AOffset to AOffset + (ATo - AFrom) - 1 do
      begin
        V := LSource.Items[I];
        if (V.JSONType <> jtNumber) or (V.AsFloat < -1) or (V.AsFloat > 127) or
           (Frac(V.AsFloat) <> 0) then Exit;
      end;
      LReference := TJSONArray.Create;
      LNotes := TJSONArray.Create;
      Result := TJSONObject.Create(['start_step', AFrom, 'end_step', ATo,
        'source_start_step', AOffset, 'reference', LReference, 'performed', LNotes]);
      for LKey in ['source_id', 'sample_rate', 'first_frame', 'end_frame'] do
        if ASource.Find(LKey) <> nil then Result.Add(LKey, ASource.Find(LKey).Clone);
      LShared := 0;
      LMatches := 0;
      LCompared := 0;
      LHavePair := False;
      LGroups := nil;
      LPrevious := 0;
      LPreviousRef := 0;
      for I := AFrom to ATo - 1 do
      begin
        LRef := LSource.Integers[AOffset + I - AFrom];
        LNote := LFirstLead[B * 8 + I];
        LReference.Add(LRef);
        LNotes.Add(Max(-1, LNote));
        AddStrikeGroup(Result);
        if (LRef < 0) or (LNote < 0) then
        begin
          { Preserve a common gap. A missed, added or polyphonic attack
            breaks adjacency, so it cannot earn a matching interval. }
          if (LRef >= 0) or (LNote <> -1) or (LSteps.Objects[I].Get('action', -1) = 1) then
            LHavePair := False;
          Continue;
        end;
        if LHavePair then
        begin
          Inc(LCompared);
          if LRef - LPreviousRef = LNote - LPrevious then Inc(LMatches);
        end;
        LHavePair := True;
        LPreviousRef := LRef;
        LPrevious := LNote;
        Inc(LShared);
      end;
      Result.Add('shared_steps', LShared);
      Result.Add('compared_intervals', LCompared);
      Result.Add('matching_intervals', LMatches);
    end;

  begin
    LPhrases := Result.FindPath('phrase_graph.phrases');
    if not (LPhrases is TJSONArray) or
       not (Result.FindPath('phrase_graph.opening') is TJSONObject) then Exit;
    LOpen := TJSONObject(Result.FindPath('phrase_graph.opening'));
    if not LOpen.Find('head', LHead) or not LOpen.Find('steps', LSteps) then Exit;
    LSplit := LOpen.Get('split_step', -1);
    LEnd := LOpen.Get('phrase_end_step', -1);
    if (LSplit <= 0) or (LSplit >= LEnd) or (LEnd > 16) or (LSteps.Count < LEnd) then Exit;
    for S := 0 to LEnd - 1 do
      if not (LSteps.Items[S] is TJSONObject) or
         not (LSteps.Objects[S].Get('action', -1) in [0..2]) then Exit;
    LBank := Result.FindPath('learned_style.motif_bank.motifs');
    for P := 0 to LPhrases.Count - 1 do
    begin
      if not (LPhrases.Items[P] is TJSONObject) then Continue;
      LRow := TJSONObject(LPhrases.Items[P]);
      B := LRow.Get('start_bar', -1);
      if not LRow.Get('plays_hook', False) or (LRow.Get('phrase', -1) <> P) or
         (B < 0) or (Int64(B) * 8 + LEnd > Length(LFirstLead)) or
         (LRow.Find('hook_comparison') <> nil) then Continue;
      LDonor := nil;
      if LRow.Find('hook_answer', LVariant) then
      begin
        K := LVariant.Get('slot', -1);
        E := LVariant.Get('example', -1);
        if not (LBank is TJSONArray) or (K < 0) or (K >= LBank.Count) or
           not (LBank.Items[K] is TJSONObject) then Continue;
        LDonor := TJSONObject(LBank.Items[K]);
        LExamples := LDonor.Find('examples');
        if not (LExamples is TJSONArray) or (E < 0) or (E >= LExamples.Count) or
           not (LExamples.Items[E] is TJSONObject) then Continue;
        LAnswer := TJSONObject(LExamples.Items[E]);
        if not SourceMatches(LVariant, LAnswer) then Continue;
        LStart := LVariant.Get('start_step', -1);
      end
      else
      begin
        if (LRow.Find('hook_answer') <> nil) or not LOpen.Find('answer', LAnswer) then Continue;
        LStart := LOpen.Get('answer_start_step', -1);
      end;
      LComparison := TJSONObject.Create;
      try
        LComparison.Add('head', Fragment(LHead, nil, 0, LSplit, 0));
        LComparison.Add('ending', Fragment(LAnswer, LDonor, LSplit, LEnd, LStart));
        if not (LComparison.Find('head') is TJSONObject) or
           not (LComparison.Find('ending') is TJSONObject) then Continue;
        LPlanned := TJSONArray.Create;
        LComparison.Add('planned_steps', LPlanned);
        LPlayedSteps := TJSONArray.Create;
        LComparison.Add('played_steps', LPlayedSteps);
        for S := 0 to LEnd - 1 do
        begin
          if LSteps.Objects[S].Get('action', -1) = 1 then LPlanned.Add(S);
          if LFirstLead[B * 8 + S] <> -1 then LPlayedSteps.Add(S);
        end;
        LRow.Add('hook_comparison', LComparison);
        LComparison := nil;
      finally
        LComparison.Free;
      end;
    end;
  end;

  procedure AddThemePitches;
  var
    LPhrases, LBank, LExamples, LSource: TJSONData;
    LRow, LLine: TJSONObject;
    LRows, LPlayedPitches: TJSONArray;
    P, B, K, E, S, LAnchor, LShared, LSame, LNote, LShift: Integer;
    LValid: Boolean;
  begin
    LPhrases := Result.FindPath('phrase_graph.phrases');
    LBank := Result.FindPath('learned_style.motif_bank.motifs');
    if not (LPhrases is TJSONArray) or not (LBank is TJSONArray) then Exit;
    LRows := nil;
    for P := 0 to LPhrases.Count - 1 do
    begin
      if not (LPhrases.Items[P] is TJSONObject) then Continue;
      LRow := TJSONObject(LPhrases.Items[P]);
      if (LRow.Get('phrase', -1) <> P) or not LRow.Find('theme_line', LLine) then Continue;
      K := LRow.Get('motif_slot', -1);
      if (K < 0) or (K >= LBank.Count) or not (LBank.Items[K] is TJSONObject) then Continue;
      LExamples := TJSONObject(LBank.Items[K]).Find('examples');
      E := LLine.Get('example_index', -1);
      if not (LExamples is TJSONArray) or (E < 0) or (E >= LExamples.Count) or
         not (LExamples.Items[E] is TJSONObject) then Continue;
      LSource := TJSONObject(LExamples.Items[E]).Find('lead_attacks');
      B := LRow.Get('start_bar', -1);
      if not (LSource is TJSONArray) or (LSource.Count <> 16) or (B < 0) or
         (B + Int64(2) > Length(LFirstLead) div 8) or (LRow.Get('end_bar', -1) <> B + 1) then Continue;

      { Align once at the first common attack. Count signed semitone
        distances, so playing an octave as a unison remains visible. }
      LAnchor := -1;
      LShift := 0;
      LShared := 0;
      LSame := 0;
      LValid := True;
      for S := 0 to 15 do
      begin
        if (LSource.Items[S].JSONType <> jtNumber) or (LSource.Items[S].AsFloat < -1) or
           (LSource.Items[S].AsFloat > 127) or (Frac(LSource.Items[S].AsFloat) <> 0) then
        begin
          LValid := False;
          Break;
        end;
        LNote := LFirstLead[B * 8 + S];
        if (LNote < 0) or (LSource.Items[S].AsInteger < 0) then Continue;
        Inc(LShared);
        if LAnchor < 0 then
        begin
          LAnchor := S;
          LShift := LNote - LSource.Items[S].AsInteger;
        end
        else if LNote - LSource.Items[S].AsInteger = LShift then Inc(LSame);
      end;
      if not LValid or (LShared < 2) then Continue;
      if LRows = nil then
      begin
        LRows := TJSONArray.Create;
        LScore.Add('theme_pitches', LRows);
      end;
      while LRows.Count < P do LRows.Add;
      LPlayedPitches := TJSONArray.Create;
      LRows.Add(TJSONObject.Create(['anchor_step', LAnchor, 'shared_steps', LShared,
        'matching_intervals', LSame, 'reference', LSource.Clone, 'performed', LPlayedPitches]));
      for S := 0 to 15 do LPlayedPitches.Add(Max(-1, LFirstLead[B * 8 + S]));
    end;
  end;

  procedure CopyDirections(const AOwner: TJSONObject);
  var
    LMulti: TJSONObject;
  begin
    if (AOwner = nil) or (Result.Find('directions') <> nil) or
       (AOwner.Find('multi_graph') = nil) or (AOwner.Find('multi_graph').JSONType <> jtObject) then Exit;
    LMulti := AOwner.Objects['multi_graph'];
    if (LMulti.Find('directions') <> nil) and (LMulti.Find('directions').JSONType = jtObject) then
      Result.Add('directions', LMulti.Objects['directions'].Clone);
  end;

  function PitchPoints(const ACurve: TMusicPitchCurve): TJSONArray;
  var
    P: Integer;
  begin
    Result := TJSONArray.Create;
    for P := 0 to High(ACurve) do Result.Add(ACurve[P]);
  end;

  procedure TrackPerformedReleases(const ACell: TMusicDecisionCell);
  var
    V, LReleaseStep: Integer;
    LRelease, LStepLimit: Int64;
  begin
    { A hold is still part of the written score after an early release.
      Keep the score intact and mark the actual gate for the player view. }
    LRelease := 0;
    for V := 0 to Min(2, High(ACell.Parts)) do
      case ACell.Parts[V].Action of
        caRest:
          begin
            if (V = 1) and LChordActive then LRelease := LPerfFrame;
            LPlayedRelease[V] := 0;
          end;
        caAttack:
          begin
            LPlayedRelease[V] := 0;
            if (V <= High(ACell.Gates)) and (ACell.Gates[V].GateFrames > 0) then
              LPlayedRelease[V] := LPerfFrame + ACell.Gates[V].GateFrames;
          end;
      end;
    if Length(ACell.Parts) < 2 then Exit;
    LChordActive := (ACell.Parts[1].Action <> caRest) and
      ((LPlayedRelease[1] = 0) or (LPlayedRelease[1] > LPerfFrame));
    if LChordActive and (LPlayedRelease[1] > 0) and
       (LPlayedRelease[1] <= LPerfFrame + ACell.FrameCount) then
    begin
      LRelease := LPlayedRelease[1];
      LChordActive := False;
    end;
    if LRelease = 0 then Exit;
    { A release exactly on a step boundary belongs to the preceding step. }
    LReleaseStep := LStep;
    if (LStep > 0) and (LRelease = LStepFrames[LStep]) then Dec(LReleaseStep);
    while (LReleaseStep + 1 < LTotalCells) and
          (LStepFrames[LReleaseStep + 1] < LRelease) do Inc(LReleaseStep);
    if LReleaseStep + 1 < LTotalCells then LStepLimit := LStepFrames[LReleaseStep + 1]
    else LStepLimit := LMusicFrames;
    if (LStepLimit > LStepFrames[LReleaseStep]) and
       (LChordReleases[LReleaseStep div 8, LReleaseStep mod 8] = 0) then
      LChordReleases[LReleaseStep div 8, LReleaseStep mod 8] := Max(1, Min(100,
        Round(100.0 * (LRelease - LStepFrames[LReleaseStep]) /
          (LStepLimit - LStepFrames[LReleaseStep]))));
  end;

  { The logical score still owns pins and bar numbers. The performed
    journal can have multiple events per cell. Use the same bounded
    encoding for both and keep the exact frame clock for audition. }
  procedure AppendPreview(const ADest: TJSONArray; const ACell: TMusicDecisionCell;
    const AStart: Int64; const APerformed: Boolean);
  var
    LItem, LNote: TJSONObject;
    LNotes, LDrums: TJSONArray;
    V, T: Integer;
    Offset: Int64;

    procedure AddExpression(const APart: Integer);
    var
      Percent: Integer;
    begin
      { The renderer consumes both fields. Physical and synth voices
        round differently, so keep the actual input pair intact. }
      if not APerformed or (ACell.Parts[APart].Action <> caAttack) then Exit;
      Percent := 100;
      if APart < Length(ACell.Expression) then
        Percent := ACell.Expression[APart].VelocityPercent;
      LNote.Add('velocity_percent', Percent);
    end;

  begin
    if ADest.Count >= CMaxPreviewCells then Exit;
    LItem := TJSONObject.Create;
    ADest.Add(LItem);
    LItem.Add('cell', ADest.Count - 1);
    LItem.Add('start_frame', AStart);
    LItem.Add('frame_count', ACell.FrameCount);
    LItem.Add('start_sec', Round((AStart / LRate) * 1000.0) / 1000.0);
    LItem.Add('dur_sec', Round((ACell.FrameCount / LRate) * 1000.0) / 1000.0);
    LNotes := TJSONArray.Create;
    LItem.Add('notes', LNotes);
    LDrums := TJSONArray.Create;
    LItem.Add('drums', LDrums);
    for V := 0 to Min(2, High(ACell.Parts)) do
      if ACell.Parts[V].Action <> caRest then
        for T := 0 to High(ACell.Parts[V].Tones) do
        begin
          LNote := TJSONObject.Create;
          LNotes.Add(LNote);
          LNote.Add('role', V);
          LNote.Add('midi', ACell.Parts[V].Tones[T].Pitch);
          LNote.Add('vel', ACell.Parts[V].Tones[T].Velocity);
          LNote.Add('attack', ACell.Parts[V].Action = caAttack);
          AddExpression(V);
          if APerformed and (LPlayedRelease[V] > 0) then
            LNote.Add('release_frame', LPlayedRelease[V]);
          if (V <= High(ACell.Gates)) and (ACell.Parts[V].Action = caAttack) then
            with ACell.Gates[V].Timing do
            begin
              Offset := MusicAttackOffset(DelayFrames, StrumStepFrames, T, Length(ACell.Parts[V].Tones));
              if Offset > 0 then LNote.Add('attack_offset_frames', Offset);
            end;
          if (V < Length(ACell.Gates)) and ACell.Gates[V].JoinPrevious then
            LNote.Add('join_previous', True);
          if (V < Length(ACell.Gates)) and HasMusicTone(ACell.Gates[V].ToneHz) then
            with ACell.Gates[V] do
              LNote.Add('tone_hz', TJSONArray.Create([ToneHz[0], ToneHz[1], ToneHz[2]]));
          if (V < Length(ACell.Gates)) and HasMusicPitchMotion(ACell.Gates[V].PitchCents) then
            LNote.Add('pitch_cents', PitchPoints(ACell.Gates[V].PitchCents));
        end;
    for V := 3 to Min(5, High(ACell.Parts)) do
      if (ACell.Parts[V].Action = caAttack) and (Length(ACell.Parts[V].Tones) > 0) then
      begin
        LNote := TJSONObject.Create(['drum', V - 3, 'midi', ACell.Parts[V].Tones[0].Pitch,
          'vel', ACell.Parts[V].Tones[0].Velocity]);
        LDrums.Add(LNote);
        AddExpression(V);
        if (V <= High(ACell.Gates)) and (ACell.Gates[V].Timing.DelayFrames > 0) then
          LNote.Add('attack_offset_frames', ACell.Gates[V].Timing.DelayFrames);
      end;
  end;

begin
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  LReq := nil;
  LMeta := nil;
  LVocab := nil;
  LStreamObj := nil;
  LReperfObj := nil;
  Result := TJSONObject.Create;
  try
    try
      LReq := ReadStudioJobRequest(ACatalogRoot, AJobId);
    except
      LReq := nil;
    end;

    LStatus := LJob.Get('status', '');
    LErr := Trim(LJob.Get('error_message', ''));
    if (LStatus = 'failed') and
      ((LErr = '') or (Pos(LegacyGenericStudioFailureMessage, LErr) = 1)) then
    begin
      LDiag := ReadStudioJobFailureDetail(ACatalogRoot, AJobId);
      if LDiag <> '' then LErr := LDiag;
    end;
    if LJob.Find('results') <> nil then
      LResults := LJob.Objects['results']
    else
      LResults := nil;

    Result.Add('format', 'pythian.studio.job.xray.v1');
    Result.Add('job_id', AJobId);
    Result.Add('kind', LJob.Get('kind', ''));
    Result.Add('status', LStatus);
    Result.Add('error_message', LErr);

    // Parent lineage for direct Re-Perform & Passage Re-Solve
    if LReq <> nil then
    begin
      Result.Add('project_id', LReq.Get('project_id', LJob.Get('project_id', '')));
      Result.Add('project_revision', LReq.Get('project_revision', 1));
      Result.Add('project_snapshot_sha256', LReq.Get('project_snapshot_sha256', ''));
      Result.Add('duration_ms', ExtractStudioJobDurationMs(LResults, LReq));
      if (LReq.Find('seeds') <> nil) and (LReq.Arrays['seeds'].Count > 0) then
        Result.Add('seed', LReq.Arrays['seeds'].Int64s[0])
      else
        Result.Add('seed', Int64(2026));
    end
    else
    begin
      Result.Add('project_id', LJob.Get('project_id', ''));
      Result.Add('project_revision', 1);
      Result.Add('project_snapshot_sha256', '');
      Result.Add('duration_ms', ExtractStudioJobDurationMs(LResults, nil));
      Result.Add('seed', Int64(2026));
    end;

    LPlanSha := '';
    LBeforeId := '';
    LHasOrig := False;
    LStyleReady := False;
    LRate := 24000;
    LClockValid := False;
    LMusicFrames := 0;
    LTotalCells := 0;
    LSettings := nil;

    if LResults <> nil then
    begin
      LPlanSha := LResults.Get('plan_sha256', '');
      LHasOrig := LResults.Find('original_reference') <> nil;
      if (LResults.Find('before') <> nil) and (LResults.Find('before').JSONType = jtObject) then
        LBeforeId := LResults.Objects['before'].Get('job_id', '');
      if (LResults.Find('style_candidate') <> nil) and
        (LResults.Find('style_candidate').JSONType = jtObject) then
        LStyleReady := LResults.Objects['style_candidate'].Get('status', '') = 'ready';
      if (LResults.Find('settings') <> nil) and (LResults.Find('settings').JSONType = jtObject) then
        LSettings := LResults.Objects['settings'];
      if (LResults.Find('decisions') <> nil) and (LResults.Find('decisions').JSONType = jtObject) then
      begin
        LMusicFrames := LResults.Objects['decisions'].Get('music_frames', Int64(0));
        LTotalCells := LResults.Objects['decisions'].Get('cells', Int64(0));
      end;
      if (LResults.Find('outputs') <> nil) and (LResults.Arrays['outputs'].Count > 0) then
      begin
        LRate := Max(1, LResults.Arrays['outputs'].Objects[0].Get('sample_rate', 24000));
        LClockValid := (LResults.Arrays['outputs'].Objects[0].Get('sample_rate', 0) > 0) and
          (LMusicFrames > 0) and
          (LResults.Arrays['outputs'].Objects[0].Get('frame_count', Int64(0)) >= LMusicFrames);
      end;
      Result.Add('material_origin', LResults.Get('material_origin', ''));
      Result.Add('runtime', LResults.Get('runtime', ''));
      Result.Add('learning_performed', LResults.Get('learning_performed', False));
    end
    else
    begin
      Result.Add('material_origin', '');
      Result.Add('runtime', '');
      Result.Add('learning_performed', False);
    end;

    Result.Add('plan_sha256', LPlanSha);
    Result.Add('has_original_reference', LHasOrig);
    Result.Add('before_job_id', LBeforeId);
    Result.Add('style_candidate_ready', LStyleReady);
    Result.Add('sample_rate', LRate);
    Result.Add('music_frames', LMusicFrames);
    Result.Add('total_cells', LTotalCells);
    Result.Add('can_reperform', (LStatus = 'completed') and (LPlanSha <> '') and (LMusicFrames > 0));
    Result.Add('can_regenerate', (LStatus = 'completed') and (LPlanSha <> '') and (LMusicFrames > 0));

    if LSettings <> nil then
    begin
      Result.Add('tempo_bpm', LSettings.Get('tempo_bpm', 116));
      Result.Add('tonic', LSettings.Get('tonic', 0));
      if LSettings.Find('instruments') is TJSONArray then
      begin
        { Retain the saved recipe separately. Older jobs may have only
          editor defaults, which say nothing about who actually played. }
        Result.Add('recipe_instruments', LSettings.Arrays['instruments'].Clone);
        Result.Add('instruments', LSettings.Arrays['instruments'].Clone);
      end
      else
        Result.Add('instruments', TJSONArray.Create(['analog-bass', 'unison-pad', 'acid-lead']));
    end
    else
    begin
      Result.Add('tempo_bpm', 116);
      Result.Add('tonic', 0);
      Result.Add('instruments', TJSONArray.Create(['analog-bass', 'unison-pad', 'acid-lead']));
    end;

    { A phrase edit re-solves the same take. Preserve explicit opening and
      reply directions in the same priority order as the worker. }
    CopyDirections(LReq);
    CopyDirections(LSettings);
    CopyPlayerSettings;

    // 1. Decode bounded musical score directly from the completed decision journal
    for I := 0 to 5 do
    begin
      LMinPitch[I] := 999;
      LMaxPitch[I] := -1;
      LAttackCounts[I] := 0;
      LPlayedAttacks[I] := 0;
      LHoldCounts[I] := 0;
      LRestCounts[I] := 0;
    end;
    LTotalPitchedCells := 0;
    LCellsArr := TJSONArray.Create;
    LScore := TJSONObject.Create;
    LScore.Add('preview_cells', 0);
    LScore.Add('total_cells', LTotalCells);
    LScore.Add('sample_rate', LRate);
    LScore.Add('cells', LCellsArr);
    LBarFrames := TJSONArray.Create;
    LScore.Add('bar_frames', LBarFrames);

    if (LResults <> nil) and (LResults.Find('decisions') <> nil) and
      (LResults.Objects['decisions'].Get('status', '') = 'completed') then
    begin
      LJournalStream := nil;
      LReader := nil;
      try
        LJournalStream := OpenStudioDecisionJournal(ACatalogRoot, LResults.Objects['decisions']);
        LReader := TMusicDecisionReader.Create(LJournalStream);
        LCellIdx := 0;
        LTimeFrames := 0;
        LChunk := Default(TMusicDecisionChunk);
        while LReader.TryNext(LChunk) do
        begin
          for I := 0 to High(LChunk.Cells) do
          begin
            Inc(LTotalPitchedCells);
            // Tally full-track attack/hold/rest/pitch statistics across every cell
            for J := 0 to Min(5, High(LChunk.Cells[I].Parts)) do
            begin
              case LChunk.Cells[I].Parts[J].Action of
                caAttack:
                begin
                  Inc(LAttackCounts[J]);
                  for K := 0 to High(LChunk.Cells[I].Parts[J].Tones) do
                  begin
                    if LChunk.Cells[I].Parts[J].Tones[K].Pitch < LMinPitch[J] then
                      LMinPitch[J] := LChunk.Cells[I].Parts[J].Tones[K].Pitch;
                    if LChunk.Cells[I].Parts[J].Tones[K].Pitch > LMaxPitch[J] then
                      LMaxPitch[J] := LChunk.Cells[I].Parts[J].Tones[K].Pitch;
                  end;
                end;
                caHold: Inc(LHoldCounts[J]);
                caRest: Inc(LRestCounts[J]);
              end;
            end;

            if (LCellIdx mod 8) = 0 then LBarFrames.Add(LTimeFrames);
            { Derive the step boundaries from the decoded clock. Never size
              a buffer from an unverified manifest count. }
            if LCellIdx >= Length(LStepFrames) then
              SetLength(LStepFrames, LCellIdx + 256);
            LStepFrames[LCellIdx] := LTimeFrames;
            AppendPreview(LCellsArr, LChunk.Cells[I], LTimeFrames, False);
            Inc(LTimeFrames, LChunk.Cells[I].FrameCount);
            Inc(LCellIdx);
          end;
        end;
        LScore.Integers['preview_cells'] := LCellsArr.Count;
        LClockValid := LClockValid and (LTimeFrames = LMusicFrames) and (LCellIdx = LTotalCells);
      except
        LClockValid := False;
      end;
      if LClockValid then LBarFrames.Add(LTimeFrames)
      else LBarFrames.Clear;
      if LScore.Integers['preview_cells'] = 0 then LCellsArr.Clear;
      LReader.Free;
      LJournalStream.Free;
    end;
    Result.Add('score', LScore);

    // 2. Stage 1 — Extraction & Source Evidence X-Ray
    LExtract := TJSONObject.Create;
    LSourcesArr := TJSONArray.Create;
    if (LResults <> nil) and (LResults.Find('playlist_learning') <> nil) and
      (LResults.Objects['playlist_learning'].Find('sources') <> nil) then
    begin
      if LResults.Objects['playlist_learning'].Find('source_activity') is TJSONObject then
        LExtract.Add('source_activity', LResults.Objects['playlist_learning'].Objects['source_activity'].Clone);
      for I := 0 to LResults.Objects['playlist_learning'].Arrays['sources'].Count - 1 do
        LSourcesArr.Add(LResults.Objects['playlist_learning'].Arrays['sources'][I].Clone);
    end;
    LExtract.Add('sources', LSourcesArr);
    if (LResults <> nil) and (LResults.Find('style_source') <> nil) then
      LExtract.Add('style_source', LResults.Objects['style_source'].Clone);
    if (LResults <> nil) and (LResults.Find('applied_sound') <> nil) then
      LExtract.Add('applied_sound', LResults.Objects['applied_sound'].Clone);

    LExtract.Add('bass_attacks', LAttackCounts[0]);
    LExtract.Add('harmony_attacks', LAttackCounts[1]);
    LExtract.Add('lead_attacks', LAttackCounts[2]);
    LExtract.Add('bass_holds', LHoldCounts[0]);
    LExtract.Add('harmony_holds', LHoldCounts[1]);
    LExtract.Add('lead_holds', LHoldCounts[2]);
    LExtract.Add('bass_rests', LRestCounts[0]);
    LExtract.Add('harmony_rests', LRestCounts[1]);
    LExtract.Add('lead_rests', LRestCounts[2]);
    if (LAttackCounts[1] + LHoldCounts[1]) > 0 then
      LChordHoldPct := Round(100.0 * LHoldCounts[1] / (LAttackCounts[1] + LHoldCounts[1]))
    else
      LChordHoldPct := 0;
    LExtract.Add('chord_hold_pct', LChordHoldPct);
    LExtract.Add('kick_hits', LAttackCounts[3]);
    LExtract.Add('snare_hits', LAttackCounts[4]);
    LExtract.Add('hat_hits', LAttackCounts[5]);
    if LMaxPitch[0] >= 0 then
      LExtract.Add('bass_range', MidiNoteLabel(LMinPitch[0]) + '-' + MidiNoteLabel(LMaxPitch[0]))
    else
      LExtract.Add('bass_range', 'none');
    if LMaxPitch[1] >= 0 then
      LExtract.Add('harmony_range', MidiNoteLabel(LMinPitch[1]) + '-' + MidiNoteLabel(LMaxPitch[1]))
    else
      LExtract.Add('harmony_range', 'none');
    if LMaxPitch[2] >= 0 then
      LExtract.Add('lead_range', MidiNoteLabel(LMinPitch[2]) + '-' + MidiNoteLabel(LMaxPitch[2]))
    else
      LExtract.Add('lead_range', 'none');

    if LStatus = 'failed' then
    begin
      LExtract.Add('health', 'error');
      LExtract.Add('diagnosis', 'Job failed: ' + LErr);
    end
    else if (LAttackCounts[0] + LAttackCounts[1] + LAttackCounts[2] = 0) then
    begin
      LExtract.Add('health', 'warn');
      LExtract.Add('diagnosis', 'The logical score has no pitched attacks. Check source gain or slice range.');
    end
    else
    begin
      LDiag := 'Logical score · ' + IntToStr(LAttackCounts[0]) + ' bass (' + LExtract.Strings['bass_range'] + '), ' +
        IntToStr(LAttackCounts[1]) + ' chords (' + IntToStr(LChordHoldPct) + '% held), ' +
        IntToStr(LAttackCounts[2]) + ' lead (' + LExtract.Strings['lead_range'] + '), ' +
        IntToStr(LAttackCounts[3] + LAttackCounts[4] + LAttackCounts[5]) + ' drums (K:' +
        IntToStr(LAttackCounts[3]) + ' S:' + IntToStr(LAttackCounts[4]) + ' H:' +
        IntToStr(LAttackCounts[5]) + ').';
      if LAttackCounts[0] = 0 then
      begin
        LExtract.Add('health', 'warn');
        LDiag := LDiag + ' Bass had 0 attacks.';
      end
      else
        LExtract.Add('health', 'ok');
      LExtract.Add('diagnosis', LDiag);
    end;
    Result.Add('extraction', LExtract);
    Result.Add('provenance', ReadStudioJobProvenance(ACatalogRoot, AJobId));

    // 3. Stage 2 - WFC Graph 9-Provider X-Ray
    LGraph := TJSONObject.Create;
    LProvsArr := TJSONArray.Create;
    LGraph.Add('providers', LProvsArr);
    LTotTokens := 0;
    LTotStates := 0;
    LWeakCount := 0;
    LSingleCount := 0;
    LWeakName := '';

    LVocabPath := FindArtifactJobDir(ACatalogRoot, AJobId, LReq, LResults, 'musical-vocabulary.json');
    LStreamPath := FindArtifactJobDir(ACatalogRoot, AJobId, LReq, LResults, 'instrumental-stream.json');
    if LStreamPath = '' then
      LStreamPath := FindArtifactJobDir(ACatalogRoot, AJobId, LReq, LResults, 'instrumental-stream-completed.json');
    if LVocabPath <> '' then
    try LVocab := ReadStudioJSON(LVocabPath); except LVocab := nil; end;
    if LStreamPath <> '' then
    try LStreamObj := ReadStudioJSON(LStreamPath); except LStreamObj := nil; end;
    CopyPassageEdit;
    LReperfPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'instrumental-reperformance.json';
    if FileExists(LReperfPath) then
    try LReperfObj := ReadStudioJSON(LReperfPath); except LReperfObj := nil; end;

    LMinP := 0;
    if (LVocab <> nil) and (LVocab.Find('providers') <> nil) then
      LMinP := LVocab.Arrays['providers'].Count
    else if (LStreamObj <> nil) and (LStreamObj.Find('models') <> nil) then
      LMinP := LStreamObj.Arrays['models'].Count;

    for I := 0 to LMinP - 1 do
    begin
      LProvRow := TJSONObject.Create;
      LKey := '';
      LTokCnt := 0;
      LStateCnt := 0;
      LStartCnt := 0;
      LEndCnt := 0;
      LSamplesArr := TJSONArray.Create;

      if (LVocab <> nil) and (LVocab.Find('providers') <> nil) and
        (I < LVocab.Arrays['providers'].Count) then
      begin
        LKey := LVocab.Arrays['providers'].Objects[I].Get('key', '');
        LTokCnt := LVocab.Arrays['providers'].Objects[I].Get('token_count', 0);
        if LVocab.Arrays['providers'].Objects[I].Find('tokens') <> nil then
        begin
          for J := 0 to Min(5, LVocab.Arrays['providers'].Objects[I].Arrays['tokens'].Count - 1) do
            LSamplesArr.Add(HumanizeTokenPreview(
              LVocab.Arrays['providers'].Objects[I].Arrays['tokens'].Objects[J].Get('value', '')));
        end;
      end;
      if LKey = '' then
      begin
        if I <= High(CProviderFallbackNames) then
          LKey := CProviderFallbackNames[I]
        else
          LKey := 'provider-' + IntToStr(I);
      end;

      if (LStreamObj <> nil) and (LStreamObj.Find('models') <> nil) and
        (I < LStreamObj.Arrays['models'].Count) then
      begin
        LModelStr := LStreamObj.Arrays['models'].Strings[I];
        if LSamplesArr.Count = 0 then
          CountWfcsModelStats(LModelStr, LMaxP, LStateCnt, LStartCnt, LEndCnt, LSamplesArr)
        else
          CountWfcsModelStats(LModelStr, LMaxP, LStateCnt, LStartCnt, LEndCnt, nil);
        if LTokCnt = 0 then LTokCnt := LMaxP;
      end;

      if LTokCnt <= 1 then
      begin
        LHealth := 'single';
        Inc(LSingleCount);
        if LWeakName = '' then LWeakName := LKey;
      end
      else if (LTokCnt < 4) or (LStateCnt < 5) then
      begin
        LHealth := 'sparse';
        Inc(LWeakCount);
        if LWeakName = '' then LWeakName := LKey;
      end
      else
        LHealth := 'rich';

      Inc(LTotTokens, LTokCnt);
      Inc(LTotStates, LStateCnt);

      LProvRow.Add('index', I);
      LProvRow.Add('key', LKey);
      LProvRow.Add('tokens', LTokCnt);
      LProvRow.Add('states', LStateCnt);
      LProvRow.Add('start_states', LStartCnt);
      LProvRow.Add('end_states', LEndCnt);
      LProvRow.Add('health', LHealth);
      LProvRow.Add('samples', LSamplesArr);
      LProvsArr.Add(LProvRow);
    end;

    LGraph.Add('provider_count', LProvsArr.Count);
    LGraph.Add('total_tokens', LTotTokens);
    LGraph.Add('total_states', LTotStates);
    if LStatus = 'failed' then
    begin
      LGraph.Add('health', 'error');
      LGraph.Add('diagnosis', 'WFC solver halted: ' + LErr);
    end
    else if LProvsArr.Count = 0 then
    begin
      LGraph.Add('health', 'warn');
      LGraph.Add('diagnosis', 'Saved style or starter model - no raw per-job vocabulary file.');
    end
    else if LSingleCount > 0 then
    begin
      LGraph.Add('health', 'warn');
      LGraph.Add('diagnosis', IntToStr(LProvsArr.Count) + ' providers (' + IntToStr(LTotTokens) +
        ' tokens, ' + IntToStr(LTotStates) + ' states). Bottleneck: ' + LWeakName +
        ' learned only 1 token - try a longer or more varied clip.');
    end
    else if LWeakCount > 0 then
    begin
      LGraph.Add('health', 'ok');
      LGraph.Add('diagnosis', IntToStr(LProvsArr.Count) + ' providers (' + IntToStr(LTotTokens) +
        ' tokens, ' + IntToStr(LTotStates) + ' states). Sparse variation in ' + LWeakName + '.');
    end
    else
    begin
      LGraph.Add('health', 'ok');
      LGraph.Add('diagnosis', 'Rich ' + IntToStr(LProvsArr.Count) + '-provider WFC graph (' +
        IntToStr(LTotTokens) + ' unique tokens, ' + IntToStr(LTotStates) + ' Markov/WFC states).');
    end;
    Result.Add('wfc_graph', LGraph);

    // 3b. Source Pure-DSP Acoustic Profile & Linked Multi-Graph Production (Graph 2)
    if (LResults <> nil) and (LResults.Find('acoustic_profile') <> nil) and
      (LResults.Find('acoustic_profile').JSONType = jtObject) then
      Result.Add('acoustic_profile', LResults.Objects['acoustic_profile'].Clone)
    else if (LResults <> nil) and (LResults.Find('playlist_learning') <> nil) and
      (LResults.Objects['playlist_learning'].Find('acoustic_profile') <> nil) and
      (LResults.Objects['playlist_learning'].Find('acoustic_profile').JSONType = jtObject) then
      Result.Add('acoustic_profile', LResults.Objects['playlist_learning'].Objects['acoustic_profile'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('acoustic_profile') <> nil) and
      (LStreamObj.Find('acoustic_profile').JSONType = jtObject) then
      Result.Add('acoustic_profile', LStreamObj.Objects['acoustic_profile'].Clone);

    if (LResults <> nil) and (LResults.Find('production_graph') <> nil) and
      (LResults.Find('production_graph').JSONType = jtObject) then
      Result.Add('production_graph', LResults.Objects['production_graph'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('production_graph') <> nil) and
      (LStreamObj.Find('production_graph').JSONType = jtObject) then
      Result.Add('production_graph', LStreamObj.Objects['production_graph'].Clone);

    if (LResults <> nil) and (LResults.Find('composition_sections') <> nil) and
      (LResults.Find('composition_sections').JSONType = jtArray) then
      Result.Add('composition_sections', LResults.Arrays['composition_sections'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('composition_sections') <> nil) and
      (LStreamObj.Find('composition_sections').JSONType = jtArray) then
      Result.Add('composition_sections', LStreamObj.Arrays['composition_sections'].Clone);

    if (LResults <> nil) and (LResults.Find('hook_return_constraints') <> nil) and
      (LResults.Find('hook_return_constraints').JSONType = jtArray) then
      Result.Add('hook_return_constraints', LResults.Arrays['hook_return_constraints'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('hook_return_constraints') <> nil) and
      (LStreamObj.Find('hook_return_constraints').JSONType = jtArray) then
      Result.Add('hook_return_constraints', LStreamObj.Arrays['hook_return_constraints'].Clone);

    try
      Result.Add('hook_kinship', CompareStudioJobHooks(ACatalogRoot, AJobId));
    except
      { Leave hook_kinship absent on non-instrumental or legacy incomplete jobs. }
    end;

    if (LResults <> nil) and (LResults.Find('orchestration_summary') <> nil) and
      (LResults.Find('orchestration_summary').JSONType = jtObject) then
      Result.Add('orchestration_summary', LResults.Objects['orchestration_summary'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('orchestration_summary') <> nil) and
      (LStreamObj.Find('orchestration_summary').JSONType = jtObject) then
      Result.Add('orchestration_summary', LStreamObj.Objects['orchestration_summary'].Clone);

    if (LResults <> nil) and (LResults.Find('phrase_graph') <> nil) and
      (LResults.Find('phrase_graph').JSONType = jtObject) then
      Result.Add('phrase_graph', LResults.Objects['phrase_graph'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('phrase_graph') <> nil) and
      (LStreamObj.Find('phrase_graph').JSONType = jtObject) then
      Result.Add('phrase_graph', LStreamObj.Objects['phrase_graph'].Clone);

    if (LResults <> nil) and (LResults.Find('rhythm_lattice') <> nil) and
      (LResults.Find('rhythm_lattice').JSONType = jtObject) then
      Result.Add('rhythm_lattice', LResults.Objects['rhythm_lattice'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('rhythm_lattice') <> nil) and
      (LStreamObj.Find('rhythm_lattice').JSONType = jtObject) then
      Result.Add('rhythm_lattice', LStreamObj.Objects['rhythm_lattice'].Clone);

    if (LResults <> nil) and (LResults.Find('evolution') <> nil) and
      (LResults.Find('evolution').JSONType = jtObject) then
      Result.Add('evolution', LResults.Objects['evolution'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('evolution') <> nil) and
      (LStreamObj.Find('evolution').JSONType = jtObject) then
      Result.Add('evolution', LStreamObj.Objects['evolution'].Clone);

    if (LReperfObj <> nil) and (LReperfObj.Find('adaptive_timbre') <> nil) and
      (LReperfObj.Find('adaptive_timbre').JSONType = jtObject) then
      Result.Add('adaptive_timbre', LReperfObj.Objects['adaptive_timbre'].Clone)
    else if (LResults <> nil) and (LResults.Find('adaptive_timbre') <> nil) and
      (LResults.Find('adaptive_timbre').JSONType = jtObject) then
      Result.Add('adaptive_timbre', LResults.Objects['adaptive_timbre'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('adaptive_timbre') <> nil) and
      (LStreamObj.Find('adaptive_timbre').JSONType = jtObject) then
      Result.Add('adaptive_timbre', LStreamObj.Objects['adaptive_timbre'].Clone);

    if (LReperfObj <> nil) and (LReperfObj.Find('physical_modeling') <> nil) and
      (LReperfObj.Find('physical_modeling').JSONType = jtObject) then
      Result.Add('physical_modeling', LReperfObj.Objects['physical_modeling'].Clone)
    else if (LResults <> nil) and (LResults.Find('physical_modeling') <> nil) and
      (LResults.Find('physical_modeling').JSONType = jtObject) then
      Result.Add('physical_modeling', LResults.Objects['physical_modeling'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('physical_modeling') <> nil) and
      (LStreamObj.Find('physical_modeling').JSONType = jtObject) then
      Result.Add('physical_modeling', LStreamObj.Objects['physical_modeling'].Clone);

    if (LResults <> nil) and (LResults.Find('vocal_track') <> nil) and
      (LResults.Find('vocal_track').JSONType = jtObject) then
      Result.Add('vocal_track', LResults.Objects['vocal_track'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('vocal_track') <> nil) and
      (LStreamObj.Find('vocal_track').JSONType = jtObject) then
      Result.Add('vocal_track', LStreamObj.Objects['vocal_track'].Clone);

    if (LReperfObj <> nil) then
    begin
      Result.Add('parent_job_id', LReperfObj.Get('parent_job_id', ''));
      Result.Add('replay_source_job_id', LReperfObj.Get('replay_source_job_id', ''));
      Result.Add('variant_summary', LReperfObj.Get('variant_summary', ''));
      Result.Add('harmonic_clash_guard', LReperfObj.Get('harmonic_clash_guard', False));
      if (LReperfObj.Find('enabled_parts') <> nil) and (LReperfObj.Find('enabled_parts').JSONType = jtArray) then
        Result.Add('enabled_parts', LReperfObj.Arrays['enabled_parts'].Clone);
      if (LReperfObj.Find('tone_rigs') <> nil) and (LReperfObj.Find('tone_rigs').JSONType = jtArray) then
        Result.Add('tone_rigs', LReperfObj.Arrays['tone_rigs'].Clone);
    end
    else
    begin
      LVarSumFallback := '';
      if LResults <> nil then
      begin
        if LResults.Get('parent_job_id', '') <> '' then
          Result.Add('parent_job_id', LResults.Get('parent_job_id', ''));
        if LResults.Get('replay_source_job_id', '') <> '' then
          Result.Add('replay_source_job_id', LResults.Get('replay_source_job_id', ''));
        LVarSumFallback := Trim(LResults.Get('variant_summary', ''));
      end;
      if (LVarSumFallback = '') and (LReq <> nil) then
      begin
        LVarSumFallback := Trim(LReq.Get('variant_label', ''));
        if (LVarSumFallback = '') and (LReq.Find('inpaint_meta') <> nil) and
           (LReq.Find('inpaint_meta').JSONType = jtObject) then
          LVarSumFallback := Trim(LReq.Objects['inpaint_meta'].Get('label', ''));
      end;
      if LVarSumFallback <> '' then
        Result.Add('variant_summary', LVarSumFallback);
      if (LStreamObj <> nil) and (LStreamObj.Find('isolation') <> nil) and
         (LStreamObj.Find('isolation').JSONType = jtObject) then
      begin
        Result.Add('isolation', LStreamObj.Objects['isolation'].Clone);
        Result.Add('harmonic_clash_guard', LStreamObj.Objects['isolation'].Get('harmonic_clash_guard', False));
        if (LStreamObj.Objects['isolation'].Find('enabled_parts') <> nil) and
           (LStreamObj.Objects['isolation'].Find('enabled_parts').JSONType = jtArray) then
          Result.Add('enabled_parts', LStreamObj.Objects['isolation'].Arrays['enabled_parts'].Clone);
      end;
    end;

    if (LResults <> nil) and (LResults.Find('instrument_selection') <> nil) and
      (LResults.Find('instrument_selection').JSONType = jtObject) then
      Result.Add('instrument_selection', LResults.Objects['instrument_selection'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('instrument_selection') <> nil) and
      (LStreamObj.Find('instrument_selection').JSONType = jtObject) then
      Result.Add('instrument_selection', LStreamObj.Objects['instrument_selection'].Clone);

    if (LResults <> nil) and (LResults.Find('style_blend') <> nil) and
      (LResults.Find('style_blend').JSONType = jtObject) then
      Result.Add('style_blend', LResults.Objects['style_blend'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('style_blend') <> nil) and
      (LStreamObj.Find('style_blend').JSONType = jtObject) then
      Result.Add('style_blend', LStreamObj.Objects['style_blend'].Clone);

    if (LResults <> nil) and (LResults.Find('learned_style') <> nil) and
      (LResults.Find('learned_style').JSONType = jtObject) then
      Result.Add('learned_style', LResults.Objects['learned_style'].Clone)
    else if (LStreamObj <> nil) and (LStreamObj.Find('learned_style') <> nil) and
      (LStreamObj.Find('learned_style').JSONType = jtObject) then
      Result.Add('learned_style', LStreamObj.Objects['learned_style'].Clone);

    LStyleSrcObj := nil;
    if (LResults <> nil) and (LResults.Find('style_source') <> nil) and
      (LResults.Find('style_source').JSONType = jtObject) then
      LStyleSrcObj := LResults.Objects['style_source']
    else if (LStreamObj <> nil) and (LStreamObj.Find('style_source') <> nil) and
      (LStreamObj.Find('style_source').JSONType = jtObject) then
      LStyleSrcObj := LStreamObj.Objects['style_source']
    else if (LReq <> nil) and (LReq.Find('style_source') <> nil) and
      (LReq.Find('style_source').JSONType = jtObject) then
      LStyleSrcObj := LReq.Objects['style_source'];
    if LStyleSrcObj <> nil then
    begin
      LTopStyleSrc := TJSONObject.Create;
      LTopStyleSrc.Add('id', LStyleSrcObj.Get('id', ''));
      LTopStyleSrc.Add('name', LStyleSrcObj.Get('name', ''));
      LTopStyleSrc.Add('sha256', LStyleSrcObj.Get('sha256', ''));
      LTopStyleSrc.Add('source_job_id', LStyleSrcObj.Get('source_job_id', ''));
      if LStyleSrcObj.Get('kind', '') <> '' then
        LTopStyleSrc.Add('kind', LStyleSrcObj.Get('kind', ''));
      if LStyleSrcObj.Get('left_style_id', '') <> '' then
        LTopStyleSrc.Add('left_style_id', LStyleSrcObj.Get('left_style_id', ''));
      if (LStyleSrcObj.Find('blend') <> nil) and
        (LStyleSrcObj.Find('blend').JSONType = jtObject) then
        LTopStyleSrc.Add('blend', LStyleSrcObj.Objects['blend'].Clone);
      if LStyleSrcObj.Find('has_form') <> nil then
        LTopStyleSrc.Add('has_form', LStyleSrcObj.Get('has_form', False));
      if LStyleSrcObj.Find('preferred_duration_ms') <> nil then
        LTopStyleSrc.Add('preferred_duration_ms', LStyleSrcObj.Get('preferred_duration_ms', Int64(0)));
      if (LStyleSrcObj.Find('source_provenance') <> nil) and
        (LStyleSrcObj.Find('source_provenance').JSONType = jtObject) then
        LTopStyleSrc.Add('source_provenance', LStyleSrcObj.Objects['source_provenance'].Clone);
      Result.Add('style_source', LTopStyleSrc);
    end;

    { Backfill project binding metadata from results/stream if request metadata was absent }
    if (Result.Get('project_id', '') = '') and (LResults <> nil) and
      (LResults.Find('project_id') <> nil) then
      Result.Strings['project_id'] := LResults.Strings['project_id'];
    if (LResults <> nil) and (LResults.Find('project_revision') <> nil) and
      (LReq = nil) then
      Result.Integers['project_revision'] := LResults.Integers['project_revision'];
    if (Result.Get('project_snapshot_sha256', '') = '') and (LResults <> nil) and
      (LResults.Find('project_snapshot_sha256') <> nil) then
      Result.Strings['project_snapshot_sha256'] := LResults.Strings['project_snapshot_sha256'];
    if (LReq = nil) and (LStreamObj <> nil) and (LStreamObj.Find('seed') <> nil) then
      Result.Int64s['seed'] := LStreamObj.Int64s['seed'];

    // 3c. Compute actual rendered mix levels (sound_design.mix.parts[I].gain * levels[I])
    LFaderLevels[0] := 75; LFaderLevels[1] := 65; LFaderLevels[2] := 60;
    LFaderLevels[3] := 80; LFaderLevels[4] := 65; LFaderLevels[5] := 50;
    for I := 0 to 5 do
    begin
      LMixGains[I] := 1.0;
      LPartEnabled[I] := True;
    end;
    LMixSettingsObj := LSettings;
    if (LMixSettingsObj = nil) and (LStreamObj <> nil) and
       (LStreamObj.Find('settings') <> nil) and (LStreamObj.Find('settings').JSONType = jtObject) then
      LMixSettingsObj := LStreamObj.Objects['settings'];
    if LMixSettingsObj <> nil then
    begin
      if (LMixSettingsObj.Find('levels') <> nil) and (LMixSettingsObj.Find('levels').JSONType = jtArray) then
        for I := 0 to Min(5, LMixSettingsObj.Arrays['levels'].Count - 1) do
          LFaderLevels[I] := LMixSettingsObj.Arrays['levels'].Integers[I];
      LMixPartsArr := nil;
      if (LMixSettingsObj.Find('sound_design') <> nil) and
         (LMixSettingsObj.Find('sound_design').JSONType = jtObject) and
         (LMixSettingsObj.Objects['sound_design'].Find('mix') <> nil) and
         (LMixSettingsObj.Objects['sound_design'].Find('mix').JSONType = jtObject) and
         (LMixSettingsObj.Objects['sound_design'].Objects['mix'].Find('parts') <> nil) and
         (LMixSettingsObj.Objects['sound_design'].Objects['mix'].Find('parts').JSONType = jtArray) then
        LMixPartsArr := LMixSettingsObj.Objects['sound_design'].Objects['mix'].Arrays['parts'];
      if LMixPartsArr <> nil then
        for I := 0 to Min(5, LMixPartsArr.Count - 1) do
          if (LMixPartsArr[I].JSONType = jtObject) and
             (LMixPartsArr.Objects[I].Find('gain') <> nil) and
             (LMixPartsArr.Objects[I].Find('gain').JSONType = jtNumber) then
          begin
            LMixGains[I] := LMixPartsArr.Objects[I].Floats['gain'];
            if LMixGains[I] < 0.0 then LMixGains[I] := 0.0;
          end;
    end;
    LEnPartsArr := nil;
    if (Result.Find('enabled_parts') <> nil) and (Result.Find('enabled_parts').JSONType = jtArray) then
      LEnPartsArr := Result.Arrays['enabled_parts']
    else if (LReq <> nil) and (LReq.Find('enabled_parts') <> nil) and (LReq.Find('enabled_parts').JSONType = jtArray) then
      LEnPartsArr := LReq.Arrays['enabled_parts'];
    if LEnPartsArr <> nil then
      for I := 0 to Min(5, LEnPartsArr.Count - 1) do
        if LEnPartsArr[I].JSONType = jtBoolean then
          LPartEnabled[I] := LEnPartsArr.Booleans[I];
    LEffLevelsArr := TJSONArray.Create;
    for I := 0 to 5 do
    begin
      LEffGains[I] := LMixGains[I] * (ToFloat64(LFaderLevels[I]) / 100.0);
      if not LPartEnabled[I] then
        LEffGains[I] := 0.0;
      LEffLevels[I] := Max(0, Round(LEffGains[I] * 100.0));
      LEffLevelsArr.Add(LEffLevels[I]);
    end;
    Result.Add('levels', LEffLevelsArr);

    // 3d. Aux Percussion Hit Counts & Stem Diagnostics (shares Hat stem bus index 5)
    LAuxConfigured := '';
    if LReq <> nil then
    begin
      LAuxConfigured := LowerCase(Trim(LReq.Get('aux_percussion', '')));
      if (LAuxConfigured = '') and (LReq.Find('multi_graph') <> nil) and
         (LReq.Find('multi_graph').JSONType = jtObject) then
        LAuxConfigured := LowerCase(Trim(LReq.Objects['multi_graph'].Get('aux_percussion', '')));
    end;
    LOrchRefObj := nil;
    if (Result.Find('orchestration_summary') <> nil) and
       (Result.Find('orchestration_summary').JSONType = jtObject) then
      LOrchRefObj := Result.Objects['orchestration_summary'];
    if (LAuxConfigured = '') and (LOrchRefObj <> nil) then
    begin
      LAuxConfigured := LowerCase(Trim(LOrchRefObj.Get('force_aux', '')));
      if LAuxConfigured = '' then
        LAuxConfigured := LowerCase(Trim(LOrchRefObj.Get('default_aux', '')));
    end;
    if LAuxConfigured = '' then LAuxConfigured := 'auto';

    LAuxKindsArr := TJSONArray.Create;
    LAuxActiveBars := 0;
    LAuxTotalBars := 0;
    LBarShakerTamb := nil;
    LBarStartsF := nil;
    LHasExactBarFrames := False;
    LProdRefObj := nil;
    if (Result.Find('production_graph') <> nil) and
       (Result.Find('production_graph').JSONType = jtObject) then
      LProdRefObj := Result.Objects['production_graph'];
    if (LProdRefObj <> nil) and (LProdRefObj.Find('bars') <> nil) and
       (LProdRefObj.Find('bars').JSONType = jtArray) then
    begin
      LProdBarsArr := LProdRefObj.Arrays['bars'];
      LAuxTotalBars := LProdBarsArr.Count;
      SetLength(LBarShakerTamb, LAuxTotalBars);
      SetLength(LBarStartsF, LAuxTotalBars);
      if (LAuxTotalBars > 0) and (LProdBarsArr[0].JSONType = jtObject) and
         (LProdBarsArr.Objects[0].Find('start_frame') <> nil) then
        LHasExactBarFrames := True;
      for I := 0 to LAuxTotalBars - 1 do
      begin
        LBarShakerTamb[I] := False;
        if LHasExactBarFrames and (LProdBarsArr[I].JSONType = jtObject) then
          LBarStartsF[I] := LProdBarsArr.Objects[I].Get('start_frame', Int64(0))
        else if (LAuxTotalBars > 0) and (LMusicFrames > 0) then
          LBarStartsF[I] := Round((ToFloat64(I) / ToFloat64(LAuxTotalBars)) * ToFloat64(LMusicFrames))
        else
          LBarStartsF[I] := 0;
        if LProdBarsArr[I].JSONType = jtObject then
        begin
          LAuxTok := LowerCase(Trim(LProdBarsArr.Objects[I].Get('aux_perc', 'none')));
          if (LAuxTok <> '') and (LAuxTok <> 'none') then
          begin
            Inc(LAuxActiveBars);
            AppendUniqueTag(LAuxKindsArr, LAuxTok);
            if (LAuxTok = 'shaker') or (LAuxTok = 'tambourine') then
              LBarShakerTamb[I] := True;
          end;
        end;
      end;
    end;

    LCowbellHits := 0;
    LRimClaveHits := 0;
    LShakerTambHits := 0;
    LPerfDecObj := nil;
    if (LResults <> nil) and (LResults.Find('performed_decisions') <> nil) and
       (LResults.Find('performed_decisions').JSONType = jtObject) and
       (LResults.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LPerfDecObj := LResults.Objects['performed_decisions']
    else if (LStreamObj <> nil) and (LStreamObj.Find('performed_decisions') <> nil) and
            (LStreamObj.Find('performed_decisions').JSONType = jtObject) and
            (LStreamObj.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LPerfDecObj := LStreamObj.Objects['performed_decisions']
    else if (LResults <> nil) and (LResults.Find('decisions') <> nil) and
            (LResults.Find('decisions').JSONType = jtObject) and
            (LResults.Objects['decisions'].Get('status', '') = 'completed') then
      LPerfDecObj := LResults.Objects['decisions'];

    if LPerfDecObj <> nil then
    begin
      LHasPerformed := (LBarFrames.Count > 1) and
        (LPerfDecObj <> LResults.Find('decisions'));
      LPlayed := TJSONArray.Create;
      FillChar(LTopKeys, SizeOf(LTopKeys), 0);
      LLeadJoins := 0;
      LLastLeadBar := -1;
      LStep := 0;
      if LHasPerformed then
      begin
        SetLength(LDrumSteps, LBarFrames.Count - 1);
        SetLength(LBackingSteps, LBarFrames.Count - 1);
        SetLength(LChordReleases, LBarFrames.Count - 1);
        LChordActive := False;
        for I := 0 to High(LPlayedRelease) do LPlayedRelease[I] := 0;
        SetLength(LLeadBars, LBarFrames.Count - 1);
        SetLength(LFirstLead, LTotalCells);
        for I := 0 to High(LFirstLead) do LFirstLead[I] := -1;
      end;
      LCowbellKey := PercussionKey(pkCowbell);
      LRimKey := PercussionKey(pkRim);
      LPerfStream := nil;
      LPerfReader := nil;
      try
        LPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LPerfDecObj);
        LPerfReader := TMusicDecisionReader.Create(LPerfStream);
        LPerfFrame := 0;
        LBarCur := 0;
        LPerfChunk := Default(TMusicDecisionChunk);
        while LPerfReader.TryNext(LPerfChunk) do
        begin
          for I := 0 to High(LPerfChunk.Cells) do
          begin
            if LHasPerformed then
            begin
              { An eighth can contain several performed cells. The display
                marks occupancy, keeping the exact attack counts separate. }
              while (LStep + 1 < LTotalCells) and (LStepFrames[LStep + 1] <= LPerfFrame) do
                Inc(LStep);
              LBar := LStep div 8;
              TrackPerformedReleases(LPerfChunk.Cells[I]);
              AppendPreview(LPlayed, LPerfChunk.Cells[I], LPerfFrame, True);
              for LBackingRole := 0 to Min(1, High(LPerfChunk.Cells[I].Parts)) do
                case LPerfChunk.Cells[I].Parts[LBackingRole].Action of
                  caAttack: LBackingSteps[LBar, LBackingRole, 0] :=
                    LBackingSteps[LBar, LBackingRole, 0] or (1 shl (LStep mod 8));
                  caHold:
                    if (LPlayedRelease[LBackingRole] = 0) or (LPlayedRelease[LBackingRole] > LPerfFrame) then
                      LBackingSteps[LBar, LBackingRole, 1] :=
                        LBackingSteps[LBar, LBackingRole, 1] or (1 shl (LStep mod 8));
                end;
              { Index a held update by its original attack, including a
                sustain into the next bar. It never adds an entry tick. }
              if Length(LPerfChunk.Cells[I].Parts) > 2 then
                case LPerfChunk.Cells[I].Parts[2].Action of
                  caRest: LLastLeadBar := -1;
                  caAttack: LLastLeadBar := LBar;
                  caHold:
                    if (LLastLeadBar >= 0) and (Length(LPerfChunk.Cells[I].Gates) > 2) and
                       HasMusicTone(LPerfChunk.Cells[I].Gates[2].ToneHz) then
                      with LLeadBars[LLastLeadBar] do
                        if Attacks > 0 then
                          with Entries[Attacks - 1] do
                          begin
                            LHold := Length(Holds);
                            SetLength(Holds, LHold + 1);
                            Holds[LHold].Frame := LPerfFrame;
                            Holds[LHold].Centers := LPerfChunk.Cells[I].Gates[2].ToneHz;
                          end;
                end;
              for J := 0 to Min(5, High(LPerfChunk.Cells[I].Parts)) do
                if LPerfChunk.Cells[I].Parts[J].Action = caAttack then
                begin
                  Inc(LPlayedAttacks[J]);
                  if J = 2 then
                  begin
                    { One tick per performed attack, including inner
                      notes. A chord shares a tick at its peak velocity. }
                    with LLeadBars[LBar] do
                    begin
                      SetLength(Entries, Attacks + 1);
                      Entries[Attacks].StepIndex := LStep;
                      Entries[Attacks].Frame := LPerfFrame;
                      if Length(LPerfChunk.Cells[I].Gates) > 2 then
                      begin
                        Inc(Entries[Attacks].Frame, LPerfChunk.Cells[I].Gates[2].Timing.DelayFrames);
                        Entries[Attacks].JoinPrevious := LPerfChunk.Cells[I].Gates[2].JoinPrevious;
                        if Entries[Attacks].JoinPrevious then
                        begin
                          Inc(JoinRequests);
                          Inc(LLeadJoins);
                        end;
                        Entries[Attacks].PitchCents := LPerfChunk.Cells[I].Gates[2].PitchCents;
                        Entries[Attacks].ToneHz := LPerfChunk.Cells[I].Gates[2].ToneHz;
                        if HasMusicTone(Entries[Attacks].ToneHz) then Inc(ToneAttacks);
                      end;
                      SetLength(Entries[Attacks].PlayedPitches, Length(LPerfChunk.Cells[I].Parts[J].Tones));
                      for K := 0 to High(LPerfChunk.Cells[I].Parts[J].Tones) do
                      begin
                        Entries[Attacks].PlayedPitches[K] := LPerfChunk.Cells[I].Parts[J].Tones[K].Pitch;
                        Entries[Attacks].Velocity := Max(Entries[Attacks].Velocity,
                          LPerfChunk.Cells[I].Parts[J].Tones[K].Velocity);
                      end;
                      Inc(Attacks);
                    end;
                    { Keep only the first onset in an eighth. A chord
                      has no unique lead pitch, even if a solo follows. }
                    if LFirstLead[LStep] = -1 then
                      if Length(LPerfChunk.Cells[I].Parts[J].Tones) = 1 then
                        LFirstLead[LStep] := LPerfChunk.Cells[I].Parts[J].Tones[0].Pitch
                      else LFirstLead[LStep] := -2;
                  end
                  else if J >= 3 then
                    LDrumSteps[LBar, J - 3] := LDrumSteps[LBar, J - 3] or (1 shl (LStep mod 8));
                end;
            end;
            if (LAuxTotalBars > 0) then
              while (LBarCur + 1 < LAuxTotalBars) and (LPerfFrame >= LBarStartsF[LBarCur + 1]) do
                Inc(LBarCur);
            if (Length(LPerfChunk.Cells[I].Parts) > 5) and
               (LPerfChunk.Cells[I].Parts[5].Action = caAttack) and
               (Length(LPerfChunk.Cells[I].Parts[5].Tones) > 0) then
            begin
              LHatPitch := LPerfChunk.Cells[I].Parts[5].Tones[0].Pitch;
              if LHasPerformed and (LHatPitch in [0..127]) then Inc(LTopKeys[LHatPitch]);
              if LHatPitch = LCowbellKey then
                Inc(LCowbellHits)
              else if LHatPitch = LRimKey then
                Inc(LRimClaveHits)
              else if (LAuxTotalBars > 0) and (LBarCur < LAuxTotalBars) and LBarShakerTamb[LBarCur] then
                Inc(LShakerTambHits);
            end;
            Inc(LPerfFrame, LPerfChunk.Cells[I].FrameCount);
          end;
        end;
        if LHasPerformed and (LPerfFrame = LMusicFrames) and
           (LPerfFrame = LPerfDecObj.Get('music_frames', Int64(0))) and
           (LPerfReader.CellCount = LPerfDecObj.Get('cells', Int64(0))) then
        begin
          LScore.Add('performed', LPlayed);
          LPlayed := nil;
          LScore.Add('performed_count', LPerfReader.CellCount);
          Result.Add('can_limit_note_length', (LResults.Find('performed_decisions') is TJSONObject) and
            (LPerfDecObj.Get('record_version', 0) >= MusicDecisionGateVersion));
          if LResults.Find('note_length_edit') is TJSONObject then
            Result.Add('note_length_edit', LResults.Objects['note_length_edit'].Clone);
          LDrumRows := TJSONArray.Create;
          LScore.Add('drum_step_masks', LDrumRows);
          for I := 0 to High(LDrumSteps) do
            LDrumRows.Add(TJSONArray.Create([LDrumSteps[I, 0], LDrumSteps[I, 1], LDrumSteps[I, 2]]));
          { A held subdivision after an attack is part of that attack.
            Column two counts only steps carried without a new strike. }
          for LBackingRole := 0 to 1 do
            if LPartEnabled[LBackingRole] then
            begin
              LBackingRows := TJSONArray.Create;
              if LBackingRole = 0 then LScore.Add('bass_step_masks', LBackingRows)
              else LScore.Add('chord_step_masks', LBackingRows);
              for I := 0 to High(LBackingSteps) do
                LBackingRows.Add(TJSONArray.Create([LBackingSteps[I, LBackingRole, 0],
                  LBackingSteps[I, LBackingRole, 1] and not LBackingSteps[I, LBackingRole, 0]]));
            end;
          if LPartEnabled[1] then
          begin
            LReleaseRows := nil;
            for I := 0 to High(LChordReleases) do
            begin
              LReleaseRow := nil;
              for J := 0 to 7 do
                if LChordReleases[I, J] > 0 then
                begin
                  if LReleaseRows = nil then
                  begin
                    LReleaseRows := TJSONArray.Create;
                    LScore.Add('played_chord_releases', LReleaseRows);
                  end;
                  while LReleaseRows.Count < I do LReleaseRows.Add(TJSONNull.Create);
                  LReleaseRow := TJSONArray.Create;
                  LReleaseRows.Add(LReleaseRow);
                  for K := 0 to 7 do LReleaseRow.Add(LChordReleases[I, K]);
                  Break;
                end;
            end;
          end;
          { The player may still re-pick an unreachable transition. }
          if LPartEnabled[2] then
          begin
            if LLeadJoins > 0 then LScore.Add('lead_join_requests', LLeadJoins);
            LLeadRows := TJSONArray.Create;
            LScore.Add('lead_by_bar', LLeadRows);
            AddThemePitches;
            AddHookComparisons;
            for I := 0 to High(LLeadBars) do
            begin
              LEntries := TJSONArray.Create;
              LLeadSummary := TJSONObject.Create(['attacks', LLeadBars[I].Attacks,
                'join_requests', LLeadBars[I].JoinRequests,
                'tone_attacks', LLeadBars[I].ToneAttacks, 'entries', LEntries]);
              LLeadRows.Add(LLeadSummary);
              LAttackPitches := TJSONArray.Create;
              LLeadSummary.Add('pitches', LAttackPitches);
              LJoined := nil;
              LCurves := nil;
              LToneCurves := nil;
              LHolds := nil;
              for J := 0 to High(LLeadBars[I].Entries) do
                with LLeadBars[I].Entries[J] do
                begin
                  LEntries.Add(TJSONArray.Create([Frame, Velocity]));
                  LNoteGroup := TJSONArray.Create;
                  LAttackPitches.Add(LNoteGroup);
                  for K := 0 to High(PlayedPitches) do LNoteGroup.Add(PlayedPitches[K]);
                  if JoinPrevious then
                  begin
                    if LJoined = nil then
                    begin
                      LJoined := TJSONArray.Create;
                      LLeadSummary.Add('join_entries', LJoined);
                    end;
                    LJoined.Add(J);
                  end;
                  if HasMusicTone(ToneHz) then
                  begin
                    if LToneCurves = nil then
                    begin
                      LToneCurves := TJSONObject.Create;
                      LLeadSummary.Add('tone_hz', LToneCurves);
                    end;
                    LToneCurves.Add(IntToStr(J), TJSONArray.Create([ToneHz[0], ToneHz[1], ToneHz[2]]));
                  end;
                  if Length(Holds) > 0 then
                  begin
                    if LHolds = nil then
                    begin
                      LHolds := TJSONObject.Create;
                      LLeadSummary.Add('held_tone_hz', LHolds);
                    end;
                    LHoldRows := TJSONArray.Create;
                    LHolds.Add(IntToStr(J), LHoldRows);
                    for LHold := 0 to High(Holds) do
                      with Holds[LHold] do
                        LHoldRows.Add(TJSONArray.Create([Frame, Centers[0], Centers[1], Centers[2]]));
                  end;
                  if HasMusicPitchMotion(PitchCents) then
                  begin
                    if LCurves = nil then
                    begin
                      LCurves := TJSONObject.Create;
                      LLeadSummary.Add('pitch_cents', LCurves);
                    end;
                    LCurves.Add(IntToStr(J), PitchPoints(PitchCents));
                  end;
                end;
            end;
          end;
          { Count the complete validated performance, including strokes
            beyond the preview. Only physical kits select cymbals by key. }
          if LPartEnabled[5] and Result.Find('physical_modeling', LPhysical) and
             LPhysical.Find('drums', LDrumModel) and LDrumModel.Get('active', False) then
            LScore.Add('cymbals', TJSONObject.Create([
              'closed', LTopKeys[PercussionKey(pkClosedHat)],
              'open', LTopKeys[PercussionKey(pkOpenHat)],
              'ride', LTopKeys[PercussionKey(pkRide)],
              'crash', LTopKeys[PhysicalCrashNote]]));
        end;
      except
        // Keep the logical preview if the performance is unavailable.
      end;
      LPlayed.Free;
      LPerfReader.Free;
      LPerfStream.Free;
    end;

    LAuxTotalHits := LCowbellHits + LRimClaveHits + LShakerTambHits;
    LExtract.Add('aux_hits', LAuxTotalHits);
    LAuxObj := TJSONObject.Create;
    LAuxObj.Add('configured', LAuxConfigured);
    LAuxObj.Add('active', (LAuxTotalHits > 0) or (LAuxActiveBars > 0));
    LAuxObj.Add('stem_bus', 'hat');
    LAuxObj.Add('stem_index', 5);
    LAuxObj.Add('active_kinds', LAuxKindsArr);
    LAuxObj.Add('active_bars', LAuxActiveBars);
    LAuxObj.Add('total_bars', LAuxTotalBars);
    LAuxObj.Add('hits', LAuxTotalHits);
    LAuxObj.Add('cowbell_hits', LCowbellHits);
    LAuxObj.Add('rim_clave_hits', LRimClaveHits);
    LAuxObj.Add('shaker_tambourine_hits', LShakerTambHits);
    Result.Add('aux_percussion', LAuxObj);

    // 4. Stage 3 — Parts / Performance Summary
    LPartsArr := TJSONArray.Create;
    for I := 0 to 5 do
    begin
      LPartObj := TJSONObject.Create;
      LPartObj.Add('index', I);
      LPartObj.Add('name', CPartLabels[I]);
      LPartObj.Add('logical_attacks', LAttackCounts[I]);
      if LScore.Find('performed_count') <> nil then
        LPartObj.Add('attacks', LPlayedAttacks[I])
      else
        LPartObj.Add('attacks', LAttackCounts[I]);
      if (I < 3) and (LSettings <> nil) and (LSettings.Find('instruments') <> nil) and
        (I < LSettings.Arrays['instruments'].Count) then
        LPartObj.Add('patch', LSettings.Arrays['instruments'].Strings[I])
      else if I >= 3 then
        LPartObj.Add('patch', 'synth-drum')
      else
        LPartObj.Add('patch', 'default');
      LPartObj.Add('level', LEffLevels[I]);
      LPartObj.Add('fader_level', LFaderLevels[I]);
      LPartObj.Add('mix_gain', Round(LEffGains[I] * 1000.0) / 1000.0);
      if (LResults <> nil) and (LResults.Find('parts') <> nil) and
        (I < LResults.Arrays['parts'].Count) then
        LPartObj.Add('wav_bytes', LResults.Arrays['parts'].Objects[I].Get('wav_bytes', Int64(0)))
      else
        LPartObj.Add('wav_bytes', Int64(0));
      LPartsArr.Add(LPartObj);
    end;
    Result.Add('parts', LPartsArr);
    { Attach track's saved mastering manifest summary (non-destructive) }
    if LStatus = 'completed' then
    begin
      try
        Result.Add('masters', ReadStudioJobMastersManifest(ACatalogRoot, AJobId));
      except
      end;
    end;
  finally
    LMeta.Free;
    LVocab.Free;
    LReperfObj.Free;
    LStreamObj.Free;
    LReq.Free;
    LJob.Free;
  end;
end;

end.
