(*
MIT License

Copyright (c) 2026 mr-highball

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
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
  pythian.music.decisions,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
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
          LDurSec := Round(Double(LDurMs) / 1000.0);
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
  LExtract, LGraph, LScore, LProvRow, LCellObj, LNoteObj, LDrumObj, LPartObj: TJSONObject;
  LProvsArr, LSamplesArr, LCellsArr, LNotesArr, LDrumsArr, LPartsArr, LSourcesArr: TJSONArray;
  LJournalStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LCellIdx, I, J, K, LRate, LTotTokens, LTotStates, LWeakCount, LSingleCount: Integer;
  LTokCnt, LStateCnt, LStartCnt, LEndCnt, LMinP, LMaxP: Integer;
  LMinPitch, LMaxPitch, LAttackCounts, LHoldCounts, LRestCounts: array[0..5] of Integer;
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
  LHasExactBarFrames: Boolean;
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
        LRate := Max(1, LResults.Arrays['outputs'].Objects[0].Get('sample_rate', 24000));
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
      if LSettings.Find('instruments') <> nil then
        Result.Add('instruments', LSettings.Arrays['instruments'].Clone)
      else
        Result.Add('instruments', TJSONArray.Create(['analog-bass', 'unison-pad', 'acid-lead']));
    end
    else
    begin
      Result.Add('tempo_bpm', 116);
      Result.Add('tonic', 0);
      Result.Add('instruments', TJSONArray.Create(['analog-bass', 'unison-pad', 'acid-lead']));
    end;

    // 1. Decode bounded musical score directly from the completed decision journal
    for I := 0 to 5 do
    begin
      LMinPitch[I] := 999;
      LMaxPitch[I] := -1;
      LAttackCounts[I] := 0;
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

            // Emit bounded Piano Roll cells (first CMaxPreviewCells cells)
            if LCellIdx < CMaxPreviewCells then
            begin
              LCellObj := TJSONObject.Create;
              LCellObj.Add('cell', LCellIdx);
              LCellObj.Add('start_sec', Round((LTimeFrames / LRate) * 1000.0) / 1000.0);
              LCellObj.Add('dur_sec', Round((LChunk.Cells[I].FrameCount / LRate) * 1000.0) / 1000.0);
              LNotesArr := TJSONArray.Create;
              LDrumsArr := TJSONArray.Create;
              for J := 0 to Min(2, High(LChunk.Cells[I].Parts)) do
              begin
                if LChunk.Cells[I].Parts[J].Action <> caRest then
                begin
                  for K := 0 to High(LChunk.Cells[I].Parts[J].Tones) do
                  begin
                    LNoteObj := TJSONObject.Create;
                    LNoteObj.Add('role', J);
                    LNoteObj.Add('midi', LChunk.Cells[I].Parts[J].Tones[K].Pitch);
                    LNoteObj.Add('vel', LChunk.Cells[I].Parts[J].Tones[K].Velocity);
                    LNoteObj.Add('attack', LChunk.Cells[I].Parts[J].Action = caAttack);
                    LNotesArr.Add(LNoteObj);
                  end;
                end;
              end;
              for J := 3 to Min(5, High(LChunk.Cells[I].Parts)) do
              begin
                if (LChunk.Cells[I].Parts[J].Action = caAttack) and
                  (Length(LChunk.Cells[I].Parts[J].Tones) > 0) then
                begin
                  LDrumObj := TJSONObject.Create;
                  LDrumObj.Add('drum', J - 3);
                  LDrumObj.Add('vel', LChunk.Cells[I].Parts[J].Tones[0].Velocity);
                  LDrumsArr.Add(LDrumObj);
                end;
              end;
              LCellObj.Add('notes', LNotesArr);
              LCellObj.Add('drums', LDrumsArr);
              LCellsArr.Add(LCellObj);
            end;
            Inc(LTimeFrames, LChunk.Cells[I].FrameCount);
            Inc(LCellIdx);
          end;
        end;
        LScore.Integers['preview_cells'] := LCellsArr.Count;
      except
        // Keep X-Ray resilient even if a journal is missing or partial
      end;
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
      LExtract.Add('diagnosis', 'No pitched notes performed - check source gain or slice range.');
    end
    else
    begin
      LDiag := IntToStr(LAttackCounts[0]) + ' bass (' + LExtract.Strings['bass_range'] + '), ' +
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
      LEffGains[I] := LMixGains[I] * (Double(LFaderLevels[I]) / 100.0);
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
          LBarStartsF[I] := Round((Double(I) / Double(LAuxTotalBars)) * Double(LMusicFrames))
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
            if (LAuxTotalBars > 0) then
              while (LBarCur + 1 < LAuxTotalBars) and (LPerfFrame >= LBarStartsF[LBarCur + 1]) do
                Inc(LBarCur);
            if (Length(LPerfChunk.Cells[I].Parts) > 5) and
               (LPerfChunk.Cells[I].Parts[5].Action = caAttack) and
               (Length(LPerfChunk.Cells[I].Parts[5].Tones) > 0) then
            begin
              LHatPitch := LPerfChunk.Cells[I].Parts[5].Tones[0].Pitch;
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
      except
        // Keep X-Ray resilient if performed decision journal is unreadable
      end;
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
