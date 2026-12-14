(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.instrumental.publication;
{$mode delphi}
{$H+}
interface
uses fpjson, pythian.progress;
type
  TInstrumentalWorkCheck = procedure of object;
procedure PublishStudioInstrumental(const ACatalogRoot, AJobId: String;
  const ARequest, AResult, AReference: TJSONObject; const AIsPlaylist: Boolean;
  const ACheck: TInstrumentalWorkCheck; const AProgress: TWorkProgressCallback);
implementation
uses SysUtils, pythian.tools.studio.jobs, pythian.tools.studio.projects,
  pythian.tools.studio.playlist.learning, pythian.tools.listen.catalog,
  pythian.tools.studio.instrumental.config;
procedure PublishStudioInstrumental(const ACatalogRoot, AJobId: String;
  const ARequest, AResult, AReference: TJSONObject; const AIsPlaylist: Boolean;
  const ACheck: TInstrumentalWorkCheck; const AProgress: TWorkProgressCallback);
var
  LId, LDirectory, LMaterialHash, LModelHash, LOrigin: String;
  LQueue, LItem, LOutput, LAsset, LProvenance, LRange, LSpec, LChoice, LPublished: TJSONObject;
  LAssets: TJSONArray;
  LSeed: Cardinal;
  LRate: Integer;
  LFrameCount: Int64;
begin
  LDirectory := StudioJobDirectory(ACatalogRoot, AJobId);
  LMaterialHash := AResult.Strings['material_sha256'];
  LModelHash := AResult.Strings['model_sha256'];
  LOrigin := AResult.Strings['material_origin'];
  LOutput := AResult.Arrays['outputs'].Objects[0];
  LRate := LOutput.Integers['sample_rate'];
  LFrameCount := LOutput.Int64s['frame_count'];
  LSeed := ARequest.Arrays['seeds'].Int64s[0];
  LQueue := nil;
  try
    LId := 'studio_' + AJobId + '_0';
    LOutput.Add('listening_request_id', LId);
    LQueue := TJSONObject.Create;
    LQueue.Add('version', 1);
    LItem := TJSONObject.Create;
    LQueue.Add('items', TJSONArray.Create([LItem]));
    LItem.Add('id', LId);
    LItem.Add('task_id', 'instrumental-fit');
    if AIsPlaylist then LItem.Strings['task_id'] := 'playlist-learning';
    LItem.Add('kind', 'single');
    LItem.Add('question', 'Do these instruments work together as music you want to develop?');
    if AReference <> nil then
    begin
      LItem.Strings['kind'] := 'pair';
      LItem.Strings['question'] := 'Do the synthesized parts carry musical qualities you want from this original?';
    end;
    if AIsPlaylist and (ARequest.Int64s['duration_ms'] > 30000) then
    begin
      LItem.Strings['task_id'] := 'stream-continuity';
      LItem.Strings['question'] := 'Can you hear distracting restarts or gaps in this longer track?';
    end;
    LAssets := TJSONArray.Create;
    LItem.Add('assets', LAssets);
    LAsset := TJSONObject.Create;
    LAssets.Add(LAsset);
    LAsset.Add('id', 'audition'); LAsset.Add('storage', 'listening');
    LAsset.Add('role', 'generated');
    LAsset.Add('sha256', LOutput.Strings['wav_sha256']);
    LAsset.Add('sample_rate', LRate); LAsset.Add('channels', 2);
    LAsset.Add('frames', LFrameCount); LAsset.Add('bytes', LOutput.Int64s['wav_bytes']);
    LProvenance := TJSONObject.Create;
    LAsset.Add('provenance', LProvenance);
    LProvenance.Add('material_sha256', LMaterialHash);
    LProvenance.Add('material_origin', LOrigin);
    LProvenance.Add('model_sha256', LModelHash);
    if AIsPlaylist then
      LProvenance.Add('policy_sha256', StudioTextHash(StudioPlaylistLearningPolicy + '|' +
        StudioPlaylistAnalysisPolicy + '|' + StudioPlaylistOrigin))
    else LProvenance.Add('policy_sha256', StudioTextHash('pythian instrumental starter studio v1'));
    LProvenance.Add('parameter_sha256', ARequest.Strings['request_sha256']);
    LProvenance.Add('split', 'development'); LProvenance.Add('seed', Int64(LSeed));
    LRange := TJSONObject.Create;
    LItem.Add('ranges', TJSONArray.Create([LRange]));
    LRange.Add('asset_id', 'audition'); LRange.Add('start_frame', 0);
    LRange.Add('end_frame', LFrameCount);
    if AReference <> nil then
    begin
      LAsset := TJSONObject.Create;
      LAssets.Add(LAsset);
      LAsset.Add('id', 'original_reference');
      LAsset.Add('storage', 'listening');
      LAsset.Add('role', 'reference');
      LAsset.Add('sha256', AReference.Strings['wav_sha256']);
      LAsset.Add('sample_rate', AReference.Integers['sample_rate']);
      LAsset.Add('channels', AReference.Integers['channels']);
      LAsset.Add('frames', AReference.Int64s['frame_count']);
      LAsset.Add('bytes', AReference.Int64s['wav_bytes']);
      LProvenance := TJSONObject.Create;
      LAsset.Add('provenance', LProvenance);
      LProvenance.Add('source_sha256', AReference.Strings['wav_sha256']);
      LProvenance.Add('source_group', AReference.Strings['source_group']);
      LProvenance.Add('clock_id', AReference.Strings['clock_id']);
      LProvenance.Add('partition', AReference.Strings['partition']);
      LRange := TJSONObject.Create;
      LItem.Arrays['ranges'].Add(LRange);
      LRange.Add('asset_id', 'original_reference');
      LRange.Add('start_frame', 0);
      LRange.Add('end_frame', AReference.Int64s['frame_count']);
    end;
    LSpec := TJSONObject.Create; LItem.Add('answer_spec', LSpec);
    LChoice := TJSONObject.Create; LSpec.Add('choices', TJSONArray.Create([LChoice]));
    LSpec.Add('scores', TJSONArray.Create);
    LChoice.Add('id', 'instrumental_fit');
    if AIsPlaylist and (ARequest.Int64s['duration_ms'] > 30000) then
      LChoice.Strings['id'] := 'continuity_breaks';
    LChoice.Add('values', TJSONArray.Create(['yes', 'no', 'unknown']));
    if AResult.Objects['settings'].Find('form') <> nil then
    begin
      LItem.Strings['task_id'] := 'section-flow';
      LItem.Strings['question'] := 'Do the sections and repeated parts work together?';
      LChoice.Strings['id'] := 'section_flow';
    end;
    if AResult.Find('style_source') <> nil then
    begin
      LItem.Strings['task_id'] := 'saved-style-fit';
      LItem.Strings['question'] := 'Does this saved style make music you want to keep developing?';
      LChoice.Strings['id'] := 'saved_style_fit';
      LAsset := LAssets.Objects[0];
      LProvenance := LAsset.Objects['provenance'];
      LProvenance.Strings['policy_sha256'] := AResult.Objects['style_source'].Strings['sha256'];
    end;
    ReportWork(AProgress, 'instrumental_save', wuItems, 0, 1);
    WriteStudioJSONNew(LDirectory + PathDelim + 'listening-publication.json', LQueue);
    if Assigned(ACheck) then ACheck;
    LPublished := AppendListeningQueue(ACatalogRoot, LDirectory + PathDelim + 'listening-publication.json');
    LPublished.Free;
    AResult.Add('publication_status', 'published');
    WriteStudioJSONNew(LDirectory + PathDelim + 'result.json', AResult);
  finally
    LQueue.Free;
  end;
end;
end.
