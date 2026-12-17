(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.listening.manifest;

{$mode delphi}
{$H+}

{ Review 8 (R8-02 & R8-06): Pure Free Pascal listening-package manifest builder
  and independent cryptographic verifier.
  - Binds every take entry strictly to its own named completed Studio job
    (source window/hash, seed, learned model, style candidate, raw master WAV,
    performed decision journal, and all 6 raw stems).
  - Separately verifies each level-matched export WAV against loudness-receipt.json.
  - Verifies the source reference excerpt WAV against original_reference.wav_sha256
    while labeling excerpt frames separately from the full learning window frames.
  - Strictly read-only on all catalog jobs and audio assets. }

interface

uses
  Classes, SysUtils, fpjson;

const
  ListeningManifestFormat = 'pythian.audition.listening_manifest.v2';

type
  TListeningTakeSpec = record
    LabelName: String;
    JobId: String;
    ExportFile: String; { basename inside 01-songs/, e.g. 'Take-A.wav' }
  end;
  TListeningTakeSpecs = array of TListeningTakeSpec;

  TListeningManifestCheck = record
    Name: String;
    Passed: Boolean;
    Expected: String;
    Actual: String;
    Detail: String;
  end;
  TListeningManifestChecks = array of TListeningManifestCheck;

  TListeningManifestReport = record
    Valid: Boolean;
    CheckCount: Integer;
    PassedCount: Integer;
    FailedCount: Integer;
    Checks: TListeningManifestChecks;
    Summary: String;
  end;

function BuildListeningPackageManifest(
  const ACatalogRoot, APackageDir, ALoudnessReceiptPath, ASourceExcerptRelPath: String;
  const ABranch, ACandidateCommit, AStartingBranch, APublishedMain: String;
  const ATakes: TListeningTakeSpecs;
  const AReplayJobId: String = '';
  const AExprV0JobId: String = '';
  const AExprV1JobId: String = ''): TJSONObject;

function VerifyListeningPackageManifest(
  const AManifest: TJSONObject;
  const ACatalogRoot, APackageDir, ALoudnessReceiptPath: String): TListeningManifestReport;

function EncodeListeningManifestReportJSON(const ARep: TListeningManifestReport): TJSONObject;
function FormatListeningManifestReportText(const ARep: TListeningManifestReport): String;

implementation

uses
  Math,
  pythian.audio,
  pythian.hash,
  pythian.tools.json,
  pythian.tools.listen.assets,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions;

const
  CStemFilePrefixes: array[0..5] of String = (
    '01-bass', '02-harmony', '03-lead', '04-kick', '05-snare', '06-hat');
  CStemPartNames: array[0..5] of String = (
    'Bass', 'Harmony', 'Lead', 'Kick', 'Snare', 'Hat');

procedure Need(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
    raise EAudio.Create('Listening manifest: ' + AMsg);
end;

function ComputeFileSha256(const APath: String): String;
var
  LFs: TFileStream;
begin
  Need(FileExists(APath), 'Required file missing: ' + APath);
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    Result := Sha256Stream(LFs, LFs.Size);
  finally
    LFs.Free;
  end;
end;

function ReadJSONObjectFile(const APath: String): TJSONObject;
var
  LFs: TFileStream;
  LBuf: RawByteString;
  LD: TJSONData;
begin
  Need(FileExists(APath), 'JSON file missing: ' + APath);
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(LBuf, LFs.Size);
    if LFs.Size > 0 then
      LFs.ReadBuffer(LBuf[1], LFs.Size);
  finally
    LFs.Free;
  end;
  LD := ParseNativeJSON(UTF8Decode(LBuf));
  if not (LD is TJSONObject) then
  begin
    LD.Free;
    raise EAudio.Create('Expected JSON object in ' + APath);
  end;
  Result := TJSONObject(LD);
end;

function JobRequestPath(const ACatalogRoot, AJobId: String): String;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) +
    'studio' + PathDelim + 'jobs' + PathDelim + AJobId + PathDelim + 'request.json';
end;

function StyleArtifactPath(const ACatalogRoot, ASha256: String): String;
begin
  Result := IncludeTrailingPathDelimiter(ListeningAssetDirectory(ACatalogRoot)) + 'styles' +
    PathDelim + ASha256 + '.pysg';
end;

function ComputeDecisionJournalSha256(const ACatalogRoot: String;
  const ADecObj: TJSONObject): String;
var
  LS: TFileStream;
begin
  Need(ADecObj <> nil, 'Decision receipt missing');
  LS := OpenStudioDecisionJournal(ACatalogRoot, ADecObj, nil);
  try
    Result := Sha256Stream(LS, LS.Size);
  finally
    LS.Free;
  end;
end;

procedure ExtractSourceGeometry(const AReq, ARes: TJSONObject;
  out ASrcSha, ATitle, AParentId, AParentSnap: String;
  out ASampleRate: Integer;
  out AWinStart, AWinEnd, AExcerptStart, AExcerptEnd: Int64;
  out ARefWavSha: String);
var
  LSrcObj, LParObj, LRefObj, LItemObj, LClipObj: TJSONObject;
  LArr: TJSONArray;
begin
  ASrcSha := '';
  ATitle := '';
  AParentId := '';
  AParentSnap := '';
  ASampleRate := 48000;
  AWinStart := 0;
  AWinEnd := 0;
  AExcerptStart := 0;
  AExcerptEnd := 0;
  ARefWavSha := '';

  if (ARes <> nil) and (ARes.Find('sources') is TJSONArray) and (ARes.Arrays['sources'].Count > 0) and
     (ARes.Arrays['sources'][0] is TJSONObject) then
  begin
    LSrcObj := ARes.Arrays['sources'].Objects[0];
    ASrcSha := Trim(LSrcObj.Get('source_sha256', ''));
    ATitle := Trim(LSrcObj.Get('title', ''));
    ASampleRate := Max(8000, LSrcObj.Get('sample_rate', 48000));
    AExcerptStart := LSrcObj.Get('original_start_frame', Int64(0));
    AExcerptEnd := LSrcObj.Get('original_end_frame', Int64(0));
    if LSrcObj.Find('parent') is TJSONObject then
    begin
      LParObj := LSrcObj.Objects['parent'];
      AParentId := Trim(LParObj.Get('parent_id', ''));
      AParentSnap := Trim(LParObj.Get('parent_snapshot_sha256', ''));
      AWinStart := LParObj.Get('start_frame', Int64(0));
      AWinEnd := LParObj.Get('end_frame', Int64(0));
    end;
  end;

  { Fallback to request playlist clip bounds if parent was omitted }
  if (AWinEnd <= AWinStart) and (AReq <> nil) and
     (AReq.Find('project_snapshot') is TJSONObject) and
     (AReq.Objects['project_snapshot'].Find('playlist') is TJSONObject) and
     (AReq.Objects['project_snapshot'].Objects['playlist'].Find('items') is TJSONArray) then
  begin
    LArr := AReq.Objects['project_snapshot'].Objects['playlist'].Arrays['items'];
    if (LArr.Count > 0) and (LArr[0] is TJSONObject) then
    begin
      LItemObj := LArr.Objects[0];
      if AParentId = '' then AParentId := Trim(LItemObj.Get('id', ''));
      if AParentSnap = '' then AParentSnap := Trim(LItemObj.Get('snapshot_sha256', ''));
      if ATitle = '' then ATitle := Trim(LItemObj.Get('title', ''));
      ASampleRate := Max(8000, LItemObj.Get('sample_rate', ASampleRate));
      if (LItemObj.Find('clips') is TJSONArray) and (LItemObj.Arrays['clips'].Count > 0) and
         (LItemObj.Arrays['clips'][0] is TJSONObject) then
      begin
        LClipObj := LItemObj.Arrays['clips'].Objects[0];
        AWinStart := LClipObj.Get('start_frame', Int64(0));
        AWinEnd := LClipObj.Get('end_frame', Int64(0));
      end;
    end;
  end;

  if (ARes <> nil) and (ARes.Find('original_reference') is TJSONObject) then
  begin
    LRefObj := ARes.Objects['original_reference'];
    ARefWavSha := Trim(LRefObj.Get('wav_sha256', ''));
    if LRefObj.Get('original_end_frame', Int64(0)) > LRefObj.Get('original_start_frame', Int64(0)) then
    begin
      AExcerptStart := LRefObj.Get('original_start_frame', Int64(0));
      AExcerptEnd := LRefObj.Get('original_end_frame', Int64(0));
    end;
    ASampleRate := Max(8000, LRefObj.Get('sample_rate', ASampleRate));
  end;
end;

function ExtractRequestSeed(const AReq: TJSONObject): Integer;
begin
  Result := -1;
  if (AReq <> nil) and (AReq.Find('seeds') is TJSONArray) and (AReq.Arrays['seeds'].Count > 0) then
    Result := AReq.Arrays['seeds'].Integers[0];
end;

function ExtractRequestEvoSteps(const AReq: TJSONObject): Integer;
begin
  Result := 0;
  if (AReq <> nil) and (AReq.Find('instrumental') is TJSONObject) and
     (AReq.Objects['instrumental'].Find('multi_graph') is TJSONObject) then
    Result := AReq.Objects['instrumental'].Objects['multi_graph'].Get('evolution_steps', 0)
  else if (AReq <> nil) and (AReq.Find('multi_graph') is TJSONObject) then
    Result := AReq.Objects['multi_graph'].Get('evolution_steps', 0);
end;

function FindLoudnessEntry(const ALoudObj: TJSONObject; const AFileName: String): TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := nil;
  if (ALoudObj = nil) or (not (ALoudObj.Find('files') is TJSONArray)) then Exit;
  LArr := ALoudObj.Arrays['files'];
  for I := 0 to LArr.Count - 1 do
    if (LArr[I] is TJSONObject) and
       SameText(Trim(LArr.Objects[I].Get('file', '')), Trim(AFileName)) then
      Exit(LArr.Objects[I]);
end;

procedure AddCheck(var ARep: TListeningManifestReport;
  const AName: String; const AOk: Boolean; const AExpected, AActual, ADetail: String);
var
  N: Integer;
begin
  N := Length(ARep.Checks);
  SetLength(ARep.Checks, N + 1);
  ARep.Checks[N].Name := AName;
  ARep.Checks[N].Passed := AOk;
  ARep.Checks[N].Expected := AExpected;
  ARep.Checks[N].Actual := AActual;
  ARep.Checks[N].Detail := ADetail;
  Inc(ARep.CheckCount);
  if AOk then Inc(ARep.PassedCount)
  else
  begin
    Inc(ARep.FailedCount);
    ARep.Valid := False;
  end;
end;

function BuildListeningPackageManifest(
  const ACatalogRoot, APackageDir, ALoudnessReceiptPath, ASourceExcerptRelPath: String;
  const ABranch, ACandidateCommit, AStartingBranch, APublishedMain: String;
  const ATakes: TListeningTakeSpecs;
  const AReplayJobId, AExprV0JobId, AExprV1JobId: String): TJSONObject;
var
  I, K, LReqSeed, LOutSeed, LSampleRate, LDurationMs, LEvoSteps: Integer;
  LReq, LJob, LRes, LLoudObj, LLoudRow, LTakeObj, LSrcObj, LExpObj, LExcerptObj: TJSONObject;
  LRepJob, LRepRes, LBaseJob, LBaseRes, LV0Job, LV0Res, LV1Job, LV1Res: TJSONObject;
  LTakesArr, LStemsArr: TJSONArray;
  LSrcSha, LTitle, LParId, LParSnap, LRefWavSha: String;
  LModelSha, LScSha, LMasterSha, LPerfSha, LDiskSha, LStemSha, LExportPath, LExcerptFullPath: String;
  LWinStart, LWinEnd, LExStart, LExEnd: Int64;
  LFirstTitle, LFirstRefSha: String;
  LFirstSR: Integer;
  LFirstWinS, LFirstWinE, LFirstExS, LFirstExE: Int64;
  LVerify: TListeningManifestReport;
begin
  Need(Length(ATakes) > 0, 'At least one take specification is required');
  LLoudObj := nil;
  if (ALoudnessReceiptPath <> '') and FileExists(ALoudnessReceiptPath) then
    LLoudObj := ReadJSONObjectFile(ALoudnessReceiptPath);

  Result := TJSONObject.Create;
  try
    Result.Add('format', ListeningManifestFormat);
    Result.Add('branch', ABranch);
    Result.Add('candidate_commit', ACandidateCommit);
    Result.Add('starting_branch', AStartingBranch);
    Result.Add('published_main', APublishedMain);

    LTakesArr := TJSONArray.Create;
    LFirstTitle := '';
    LFirstRefSha := '';
    LFirstSR := 48000;
    LFirstWinS := 0;
    LFirstWinE := 0;
    LFirstExS := 0;
    LFirstExE := 0;
    LDurationMs := 0;
    LEvoSteps := 0;
    try
      for I := 0 to High(ATakes) do
    begin
      LReq := ReadJSONObjectFile(JobRequestPath(ACatalogRoot, ATakes[I].JobId));
      LJob := ReadStudioJob(ACatalogRoot, ATakes[I].JobId);
      try
        Need((LJob <> nil) and (LJob.Find('results') is TJSONObject),
          'Completed results missing for job ' + ATakes[I].JobId);
        LRes := LJob.Objects['results'];
        LReqSeed := ExtractRequestSeed(LReq);
        Need(LReqSeed >= 0, 'Missing request seed for job ' + ATakes[I].JobId);
        Need((LRes.Find('outputs') is TJSONArray) and (LRes.Arrays['outputs'].Count > 0) and
             (LRes.Arrays['outputs'][0] is TJSONObject),
          'Missing outputs[0] for job ' + ATakes[I].JobId);
        LOutSeed := LRes.Arrays['outputs'].Objects[0].Get('seed', -1);
        Need(LOutSeed = LReqSeed,
          Format('Seed mismatch in job %s: req=%d out=%d', [ATakes[I].JobId, LReqSeed, LOutSeed]));

        if I = 0 then
        begin
          LDurationMs := LReq.Get('duration_ms', 0);
          LEvoSteps := ExtractRequestEvoSteps(LReq);
        end;

        ExtractSourceGeometry(LReq, LRes, LSrcSha, LTitle, LParId, LParSnap, LSampleRate,
          LWinStart, LWinEnd, LExStart, LExEnd, LRefWavSha);
        if I = 0 then
        begin
          LFirstTitle := LTitle;
          LFirstRefSha := LRefWavSha;
          LFirstSR := LSampleRate;
          LFirstWinS := LWinStart;
          LFirstWinE := LWinEnd;
          LFirstExS := LExStart;
          LFirstExE := LExEnd;
        end;

        LModelSha := Trim(LRes.Get('model_sha256', ''));
        Need(LModelSha <> '', 'Missing model_sha256 for job ' + ATakes[I].JobId);
        LScSha := '';
        if LRes.Find('style_candidate') is TJSONObject then
          LScSha := Trim(LRes.Objects['style_candidate'].Get('sha256', ''));
        Need(LScSha <> '', 'Missing style_candidate.sha256 for job ' + ATakes[I].JobId);
        LDiskSha := ComputeFileSha256(StyleArtifactPath(ACatalogRoot, LScSha));
        Need(SameText(LDiskSha, LScSha), 'On-disk .pysg digest mismatch for job ' + ATakes[I].JobId);

        LMasterSha := Trim(LRes.Arrays['outputs'].Objects[0].Get('wav_sha256', ''));
        Need(LMasterSha <> '', 'Missing outputs[0].wav_sha256 for job ' + ATakes[I].JobId);
        LDiskSha := ComputeFileSha256(ListeningAssetPath(ACatalogRoot, LMasterSha));
        Need(SameText(LDiskSha, LMasterSha), 'On-disk raw master WAV digest mismatch for job ' + ATakes[I].JobId);

        Need(LRes.Find('performed_decisions') is TJSONObject,
          'Missing performed_decisions for job ' + ATakes[I].JobId);
        LPerfSha := Trim(LRes.Objects['performed_decisions'].Get('sha256', ''));
        LDiskSha := ComputeDecisionJournalSha256(ACatalogRoot, LRes.Objects['performed_decisions']);
        Need(SameText(LDiskSha, LPerfSha), 'On-disk performed journal digest mismatch for job ' + ATakes[I].JobId);

        Need((LRes.Find('parts') is TJSONArray) and (LRes.Arrays['parts'].Count = 6),
          'Expected 6 part stems for job ' + ATakes[I].JobId);
        LStemsArr := TJSONArray.Create;
        for K := 0 to 5 do
        begin
          LStemSha := Trim(LRes.Arrays['parts'].Objects[K].Get('wav_sha256', ''));
          Need(LStemSha <> '', Format('Missing stem %d wav_sha256 for job %s', [K, ATakes[I].JobId]));
          LDiskSha := ComputeFileSha256(ListeningAssetPath(ACatalogRoot, LStemSha));
          Need(SameText(LDiskSha, LStemSha),
            Format('On-disk stem %d WAV digest mismatch for job %s', [K, ATakes[I].JobId]));
          LStemsArr.Add(TJSONObject.Create([
            'part_index', K,
            'name', CStemPartNames[K],
            'file_prefix', CStemFilePrefixes[K],
            'wav_sha256', LStemSha]));
        end;

        LSrcObj := TJSONObject.Create([
          'source_sha256', LSrcSha,
          'parent_id', LParId,
          'parent_snapshot_sha256', LParSnap,
          'sample_rate', LSampleRate,
          'learning_window_start_frame', LWinStart,
          'learning_window_end_frame', LWinEnd,
          'reference_excerpt_start_frame', LExStart,
          'reference_excerpt_end_frame', LExEnd,
          'reference_wav_sha256', LRefWavSha]);

        LTakeObj := TJSONObject.Create;
        LTakeObj.Add('label', ATakes[I].LabelName);
        LTakeObj.Add('job_id', ATakes[I].JobId);
        LTakeObj.Add('seed', LReqSeed);
        LTakeObj.Add('duration_ms', LReq.Get('duration_ms', 0));
        LTakeObj.Add('evolution_steps', ExtractRequestEvoSteps(LReq));
        LTakeObj.Add('source', LSrcObj);
        LTakeObj.Add('model_sha256', LModelSha);
        LTakeObj.Add('style_candidate_sha256', LScSha);
        LTakeObj.Add('master_wav_sha256', LMasterSha);
        LTakeObj.Add('performed_decisions_sha256', LPerfSha);
        LTakeObj.Add('stems', LStemsArr);

        if (ATakes[I].ExportFile <> '') and (LLoudObj <> nil) then
        begin
          LLoudRow := FindLoudnessEntry(LLoudObj, ATakes[I].ExportFile);
          Need(LLoudRow <> nil, 'Loudness receipt missing entry for ' + ATakes[I].ExportFile);
          LExportPath := IncludeTrailingPathDelimiter(APackageDir) + '01-songs' + PathDelim + ATakes[I].ExportFile;
          LDiskSha := ComputeFileSha256(LExportPath);
          Need(SameText(LDiskSha, Trim(LLoudRow.Get('out_sha256', ''))),
            'Level-matched export WAV hash disagrees with loudness-receipt.json for ' + ATakes[I].ExportFile);
          LExpObj := TJSONObject.Create([
            'file', '01-songs/' + ATakes[I].ExportFile,
            'wav_sha256', LDiskSha,
            'loudness_receipt_out_sha256', Trim(LLoudRow.Get('out_sha256', '')),
            'in_rms_db', LLoudRow.Get('in_rms_db', 0.0),
            'gain_db', LLoudRow.Get('gain_db', 0.0),
            'out_rms_db', LLoudRow.Get('out_rms_db', 0.0),
            'out_peak_db', LLoudRow.Get('out_peak_db', 0.0)]);
          LTakeObj.Add('level_matched_export', LExpObj);
        end;

        LTakesArr.Add(LTakeObj);
      finally
        LJob.Free;
        LReq.Free;
      end;
    end;

    Result.Add('source_title', LFirstTitle);
    Result.Add('duration_ms', LDurationMs);
    Result.Add('evolution_steps', LEvoSteps);
    Result.Add('guidance', 'fully_automatic_single_recording_zero_directions_zero_enrichment');
    Result.Add('learning_window', TJSONObject.Create([
      'sample_rate', LFirstSR,
      'start_frame', LFirstWinS,
      'end_frame', LFirstWinE]));

    if ASourceExcerptRelPath <> '' then
    begin
      LExcerptFullPath := IncludeTrailingPathDelimiter(APackageDir) +
        StringReplace(ASourceExcerptRelPath, '/', PathDelim, [rfReplaceAll]);
      LDiskSha := ComputeFileSha256(LExcerptFullPath);
      Need((LFirstRefSha = '') or SameText(LDiskSha, LFirstRefSha),
        'Source reference excerpt WAV digest disagrees with job original_reference.wav_sha256');
      LExcerptObj := TJSONObject.Create([
        'file', StringReplace(ASourceExcerptRelPath, '\', '/', [rfReplaceAll]),
        'wav_sha256', LDiskSha,
        'sample_rate', LFirstSR,
        'excerpt_start_frame', LFirstExS,
        'excerpt_end_frame', LFirstExE,
        'learning_window_start_frame', LFirstWinS,
        'learning_window_end_frame', LFirstWinE,
        'note', '30-second original reference excerpt; distinct from full two-minute learning window']);
      Result.Add('source_excerpt', LExcerptObj);
    end;
    except
      LTakesArr.Free;
      raise;
    end;

    Result.Add('takes', LTakesArr);

    if AReplayJobId <> '' then
    begin
      LBaseJob := ReadStudioJob(ACatalogRoot, ATakes[0].JobId);
      LRepJob := ReadStudioJob(ACatalogRoot, AReplayJobId);
      try
        Need((LBaseJob <> nil) and (LRepJob <> nil), 'Replay comparison jobs missing');
        LBaseRes := LBaseJob.Objects['results'];
        LRepRes := LRepJob.Objects['results'];
        Result.Add('deterministic_replay', TJSONObject.Create([
          'base_job_id', ATakes[0].JobId,
          'replay_job_id', AReplayJobId,
          'seed', LRepRes.Arrays['outputs'].Objects[0].Get('seed', -1),
          'master_wav_exact', SameText(
            LBaseRes.Arrays['outputs'].Objects[0].Get('wav_sha256', ''),
            LRepRes.Arrays['outputs'].Objects[0].Get('wav_sha256', '')),
          'performed_decisions_exact', SameText(
            LBaseRes.Objects['performed_decisions'].Get('sha256', ''),
            LRepRes.Objects['performed_decisions'].Get('sha256', '')),
          'replay_wav_sha256', LRepRes.Arrays['outputs'].Objects[0].Get('wav_sha256', '')]));
      finally
        LRepJob.Free;
        LBaseJob.Free;
      end;
    end;

    if (AExprV0JobId <> '') and (AExprV1JobId <> '') then
    begin
      LV0Job := ReadStudioJob(ACatalogRoot, AExprV0JobId);
      LV1Job := ReadStudioJob(ACatalogRoot, AExprV1JobId);
      try
        Need((LV0Job <> nil) and (LV1Job <> nil), 'Expression A/B jobs missing');
        LV0Res := LV0Job.Objects['results'];
        LV1Res := LV1Job.Objects['results'];
        Result.Add('phase_e_reperform_ab', TJSONObject.Create([
          'v0_job_id', AExprV0JobId,
          'v1_job_id', AExprV1JobId,
          'performed_decisions_exact', SameText(
            LV0Res.Objects['performed_decisions'].Get('sha256', ''),
            LV1Res.Objects['performed_decisions'].Get('sha256', '')),
          'mix_wav_differs', not SameText(
            LV0Res.Arrays['outputs'].Objects[0].Get('wav_sha256', ''),
            LV1Res.Arrays['outputs'].Objects[0].Get('wav_sha256', '')),
          'v0_master_wav_sha256', LV0Res.Arrays['outputs'].Objects[0].Get('wav_sha256', ''),
          'v1_master_wav_sha256', LV1Res.Arrays['outputs'].Objects[0].Get('wav_sha256', '')]));
      finally
        LV1Job.Free;
        LV0Job.Free;
      end;
    end;

    LVerify := VerifyListeningPackageManifest(Result, ACatalogRoot, APackageDir, ALoudnessReceiptPath);
    Need(LVerify.Valid, 'Built manifest failed self-verification: ' + LVerify.Summary);
  except
    Result.Free;
    LLoudObj.Free;
    raise;
  end;
  LLoudObj.Free;
end;

function VerifyListeningPackageManifest(
  const AManifest: TJSONObject;
  const ACatalogRoot, APackageDir, ALoudnessReceiptPath: String): TListeningManifestReport;
var
  I, K, LManSeed, LReqSeed, LOutSeed, LSampleRate: Integer;
  LTakesArr, LStemsArr: TJSONArray;
  LTake, LSrcMan, LExpMan, LExcerptMan, LReq, LJob, LRes, LLoudObj, LLoudRow: TJSONObject;
  LLabel, LJobId, LSrcSha, LTitle, LParId, LParSnap, LRefWavSha: String;
  LWinStart, LWinEnd, LExStart, LExEnd: Int64;
  LManModel, LActModel, LManSc, LActSc, LManMaster, LActMaster, LManPerf, LActPerf: String;
  LDiskSha, LManStem, LActStem, LExportFile, LExportPath, LPkgStemPath, LExcerptPath: String;
  LFirstRefSha: String;
  LSeenJobIds, LSeenMasters: TStringList;
begin
  Result := Default(TListeningManifestReport);
  Result.Valid := True;

  if (AManifest = nil) or (not (AManifest.Find('takes') is TJSONArray)) or
     (AManifest.Arrays['takes'].Count = 0) then
  begin
    AddCheck(Result, 'manifest.takes', False, 'non-empty array', 'missing/empty',
      'Manifest must declare at least one take');
    Result.Summary := Format('FAILED: %d/%d checks passed (%d failed)',
      [Result.PassedCount, Result.CheckCount, Result.FailedCount]);
    Exit;
  end;

  LLoudObj := nil;
  if (ALoudnessReceiptPath <> '') and FileExists(ALoudnessReceiptPath) then
  begin
    LLoudObj := ReadJSONObjectFile(ALoudnessReceiptPath);
    AddCheck(Result, 'loudness.within_tolerance',
      LLoudObj.Get('within_tolerance', False), 'true',
      BoolToStr(LLoudObj.Get('within_tolerance', False), True),
      'Loudness receipt tolerance check');
  end;

  LSeenJobIds := TStringList.Create;
  LSeenMasters := TStringList.Create;
  try
    LSeenJobIds.CaseSensitive := False;
    LSeenMasters.CaseSensitive := False;
    LFirstRefSha := '';
    LTakesArr := AManifest.Arrays['takes'];

    for I := 0 to LTakesArr.Count - 1 do
    begin
      if not (LTakesArr[I] is TJSONObject) then
      begin
        AddCheck(Result, Format('take[%d].object', [I]), False, 'object', 'invalid', 'Take entry is not an object');
        Continue;
      end;
      LTake := LTakesArr.Objects[I];
      LLabel := Trim(LTake.Get('label', Format('take_%d', [I])));
      LJobId := Trim(LTake.Get('job_id', ''));
      AddCheck(Result, LLabel + '.job_id_unique',
        (LJobId <> '') and (LSeenJobIds.IndexOf(LJobId) < 0),
        'unique non-empty job_id', LJobId, 'Each take must bind to its own unique job');
      if LJobId <> '' then LSeenJobIds.Add(LJobId);

      if not FileExists(JobRequestPath(ACatalogRoot, LJobId)) then
      begin
        AddCheck(Result, LLabel + '.request_exists', False, 'present', 'missing',
          'Missing request.json for ' + LJobId);
        Continue;
      end;

      LReq := ReadJSONObjectFile(JobRequestPath(ACatalogRoot, LJobId));
      LJob := ReadStudioJob(ACatalogRoot, LJobId);
      try
        if (LJob = nil) or (not (LJob.Find('results') is TJSONObject)) then
        begin
          AddCheck(Result, LLabel + '.results_exists', False, 'completed results', 'missing',
            'Job has no completed results');
          Continue;
        end;
        LRes := LJob.Objects['results'];

        { 1. Seed }
        LManSeed := LTake.Get('seed', -1);
        LReqSeed := ExtractRequestSeed(LReq);
        LOutSeed := -1;
        if (LRes.Find('outputs') is TJSONArray) and (LRes.Arrays['outputs'].Count > 0) and
           (LRes.Arrays['outputs'][0] is TJSONObject) then
          LOutSeed := LRes.Arrays['outputs'].Objects[0].Get('seed', -1);
        AddCheck(Result, LLabel + '.seed',
          (LManSeed >= 0) and (LManSeed = LReqSeed) and (LManSeed = LOutSeed),
          Format('%d (req=%d out=%d)', [LManSeed, LReqSeed, LOutSeed]),
          IntToStr(LManSeed), 'Manifest seed must match both request and completed output');

        { 2. Source clip identity & learning window }
        ExtractSourceGeometry(LReq, LRes, LSrcSha, LTitle, LParId, LParSnap, LSampleRate,
          LWinStart, LWinEnd, LExStart, LExEnd, LRefWavSha);
        if (I = 0) and (LRefWavSha <> '') then LFirstRefSha := LRefWavSha;
        if LTake.Find('source') is TJSONObject then
        begin
          LSrcMan := LTake.Objects['source'];
          AddCheck(Result, LLabel + '.source_sha256',
            (LSrcSha <> '') and SameText(Trim(LSrcMan.Get('source_sha256', '')), LSrcSha),
            LSrcSha, Trim(LSrcMan.Get('source_sha256', '')), 'Source clip SHA-256 matches job receipt');
          AddCheck(Result, LLabel + '.learning_window',
            (LSrcMan.Get('learning_window_start_frame', Int64(-1)) = LWinStart) and
            (LSrcMan.Get('learning_window_end_frame', Int64(-1)) = LWinEnd),
            Format('%d..%d', [LWinStart, LWinEnd]),
            Format('%d..%d', [LSrcMan.Get('learning_window_start_frame', Int64(-1)),
                              LSrcMan.Get('learning_window_end_frame', Int64(-1))]),
            'Learning window frames match job receipt');
        end
        else
          AddCheck(Result, LLabel + '.source_block', False, 'present', 'missing',
            'Take manifest missing source geometry block');

        { 3. Model & style_candidate }
        LManModel := Trim(LTake.Get('model_sha256', ''));
        LActModel := Trim(LRes.Get('model_sha256', ''));
        AddCheck(Result, LLabel + '.model_sha256',
          (LActModel <> '') and SameText(LManModel, LActModel),
          LActModel, LManModel, 'Learned model SHA-256 matches completed job');

        LManSc := Trim(LTake.Get('style_candidate_sha256', ''));
        LActSc := '';
        if LRes.Find('style_candidate') is TJSONObject then
          LActSc := Trim(LRes.Objects['style_candidate'].Get('sha256', ''));
        if (LManSc <> '') or (LActSc <> '') then
        begin
          AddCheck(Result, LLabel + '.style_candidate_sha256',
            (LActSc <> '') and SameText(LManSc, LActSc),
            LActSc, LManSc, 'style_candidate SHA-256 matches completed job');
          if (LActSc <> '') and FileExists(StyleArtifactPath(ACatalogRoot, LActSc)) then
          begin
            LDiskSha := ComputeFileSha256(StyleArtifactPath(ACatalogRoot, LActSc));
            AddCheck(Result, LLabel + '.style_candidate_disk',
              SameText(LDiskSha, LActSc), LActSc, LDiskSha, 'On-disk .pysg matches SHA-256');
          end
          else
            AddCheck(Result, LLabel + '.style_candidate_disk', False, LActSc, 'missing',
              'Missing .pysg file on disk');
        end;

        { 4. Raw master WAV (receipt + live disk SHA-256) }
        LManMaster := Trim(LTake.Get('master_wav_sha256', ''));
        LActMaster := '';
        if (LRes.Find('outputs') is TJSONArray) and (LRes.Arrays['outputs'].Count > 0) then
          LActMaster := Trim(LRes.Arrays['outputs'].Objects[0].Get('wav_sha256', ''));
        AddCheck(Result, LLabel + '.master_wav_receipt',
          (LActMaster <> '') and SameText(LManMaster, LActMaster),
          LActMaster, LManMaster, 'Manifest raw master SHA-256 matches completed job');
        if (LActMaster <> '') and FileExists(ListeningAssetPath(ACatalogRoot, LActMaster)) then
        begin
          LDiskSha := ComputeFileSha256(ListeningAssetPath(ACatalogRoot, LActMaster));
          AddCheck(Result, LLabel + '.master_wav_disk',
            SameText(LDiskSha, LManMaster), LManMaster, LDiskSha,
            'Raw master WAV on disk matches manifest SHA-256');
        end
        else
          AddCheck(Result, LLabel + '.master_wav_disk', False, LManMaster, 'missing',
            'Raw master WAV missing from catalog listening store');
        if LManMaster <> '' then LSeenMasters.Add(LManMaster);

        { 5. Performed decisions journal (receipt + live disk SHA-256) }
        LManPerf := Trim(LTake.Get('performed_decisions_sha256', ''));
        LActPerf := '';
        if LRes.Find('performed_decisions') is TJSONObject then
          LActPerf := Trim(LRes.Objects['performed_decisions'].Get('sha256', ''));
        AddCheck(Result, LLabel + '.performed_decisions_receipt',
          (LActPerf <> '') and SameText(LManPerf, LActPerf),
          LActPerf, LManPerf, 'Manifest performed journal SHA-256 matches completed job');
        if (LActPerf <> '') and (LRes.Find('performed_decisions') is TJSONObject) then
        begin
          LDiskSha := ComputeDecisionJournalSha256(ACatalogRoot, LRes.Objects['performed_decisions']);
          AddCheck(Result, LLabel + '.performed_decisions_disk',
            SameText(LDiskSha, LManPerf), LManPerf, LDiskSha,
            'Performed journal on disk matches manifest SHA-256');
        end;

        { 6. All six stems (receipt + catalog disk + packaged stem if present) }
        if (LTake.Find('stems') is TJSONArray) and (LTake.Arrays['stems'].Count = 6) and
           (LRes.Find('parts') is TJSONArray) and (LRes.Arrays['parts'].Count = 6) then
        begin
          LStemsArr := LTake.Arrays['stems'];
          for K := 0 to 5 do
          begin
            LManStem := Trim(LStemsArr.Objects[K].Get('wav_sha256', ''));
            LActStem := Trim(LRes.Arrays['parts'].Objects[K].Get('wav_sha256', ''));
            AddCheck(Result, Format('%s.stem[%d].receipt', [LLabel, K]),
              (LActStem <> '') and SameText(LManStem, LActStem),
              LActStem, LManStem, 'Stem ' + CStemPartNames[K] + ' matches job receipt');
            if (LActStem <> '') and FileExists(ListeningAssetPath(ACatalogRoot, LActStem)) then
            begin
              LDiskSha := ComputeFileSha256(ListeningAssetPath(ACatalogRoot, LActStem));
              AddCheck(Result, Format('%s.stem[%d].disk', [LLabel, K]),
                SameText(LDiskSha, LManStem), LManStem, LDiskSha,
                'Raw stem WAV on disk matches manifest');
            end
            else
              AddCheck(Result, Format('%s.stem[%d].disk', [LLabel, K]), False, LManStem, 'missing',
                'Missing raw stem WAV in catalog');

            if APackageDir <> '' then
            begin
              LPkgStemPath := IncludeTrailingPathDelimiter(APackageDir) +
                '02-reference-and-stems' + PathDelim + LLabel + '-stems' + PathDelim +
                CStemFilePrefixes[K] + '.wav';
              if FileExists(LPkgStemPath) then
              begin
                LDiskSha := ComputeFileSha256(LPkgStemPath);
                AddCheck(Result, Format('%s.stem[%d].packaged', [LLabel, K]),
                  SameText(LDiskSha, LManStem), LManStem, LDiskSha,
                  'Packaged stem WAV matches manifest');
              end;
            end;
          end;
        end
        else
          AddCheck(Result, LLabel + '.stems_count', False, '6 stems', 'missing/wrong count',
            'Manifest and job must both declare all 6 stems');

        { 7. Level-matched export WAV verified separately against loudness-receipt.json }
        if (LLoudObj <> nil) and (LTake.Find('level_matched_export') is TJSONObject) then
        begin
          LExpMan := LTake.Objects['level_matched_export'];
          LExportFile := ExtractFileName(StringReplace(Trim(LExpMan.Get('file', '')), '/', PathDelim, [rfReplaceAll]));
          LLoudRow := FindLoudnessEntry(LLoudObj, LExportFile);
          if LLoudRow = nil then
            AddCheck(Result, LLabel + '.loudness_entry', False, LExportFile, 'missing',
              'Export missing from loudness-receipt.json')
          else
          begin
            AddCheck(Result, LLabel + '.export_vs_loudness_receipt',
              SameText(Trim(LExpMan.Get('wav_sha256', '')), Trim(LLoudRow.Get('out_sha256', ''))),
              Trim(LLoudRow.Get('out_sha256', '')), Trim(LExpMan.Get('wav_sha256', '')),
              'Manifest export hash agrees with loudness-receipt.json');
            LExportPath := IncludeTrailingPathDelimiter(APackageDir) +
              StringReplace(Trim(LExpMan.Get('file', '')), '/', PathDelim, [rfReplaceAll]);
            if FileExists(LExportPath) then
            begin
              LDiskSha := ComputeFileSha256(LExportPath);
              AddCheck(Result, LLabel + '.export_wav_disk',
                SameText(LDiskSha, Trim(LLoudRow.Get('out_sha256', ''))),
                Trim(LLoudRow.Get('out_sha256', '')), LDiskSha,
                'Level-matched export WAV on disk matches loudness-receipt.json');
            end
            else
              AddCheck(Result, LLabel + '.export_wav_disk', False,
                Trim(LLoudRow.Get('out_sha256', '')), 'missing',
                'Export WAV file missing: ' + LExportPath);
          end;
        end;
      finally
        LJob.Free;
        LReq.Free;
      end;
    end;

    { 8. R8-06 Source reference excerpt verification }
    if (AManifest.Find('source_excerpt') is TJSONObject) and (APackageDir <> '') then
    begin
      LExcerptMan := AManifest.Objects['source_excerpt'];
      LExcerptPath := IncludeTrailingPathDelimiter(APackageDir) +
        StringReplace(Trim(LExcerptMan.Get('file', '')), '/', PathDelim, [rfReplaceAll]);
      if FileExists(LExcerptPath) then
      begin
        LDiskSha := ComputeFileSha256(LExcerptPath);
        AddCheck(Result, 'source_excerpt.disk_vs_manifest',
          SameText(LDiskSha, Trim(LExcerptMan.Get('wav_sha256', ''))),
          Trim(LExcerptMan.Get('wav_sha256', '')), LDiskSha,
          'Source reference excerpt WAV on disk matches manifest SHA-256');
        if LFirstRefSha <> '' then
          AddCheck(Result, 'source_excerpt.disk_vs_job_receipt',
            SameText(LDiskSha, LFirstRefSha), LFirstRefSha, LDiskSha,
            'Source reference excerpt WAV matches job original_reference.wav_sha256');
      end
      else
        AddCheck(Result, 'source_excerpt.exists', False, Trim(LExcerptMan.Get('wav_sha256', '')), 'missing',
          'Missing promised source reference excerpt: ' + LExcerptPath);

      AddCheck(Result, 'source_excerpt.frames_labeled_separately',
        (LExcerptMan.Get('excerpt_end_frame', Int64(0)) > LExcerptMan.Get('excerpt_start_frame', Int64(0))) and
        (LExcerptMan.Get('learning_window_end_frame', Int64(0)) > LExcerptMan.Get('learning_window_start_frame', Int64(0))),
        'explicit excerpt + learning window frames',
        Format('excerpt=%d..%d window=%d..%d', [
          LExcerptMan.Get('excerpt_start_frame', Int64(0)),
          LExcerptMan.Get('excerpt_end_frame', Int64(0)),
          LExcerptMan.Get('learning_window_start_frame', Int64(0)),
          LExcerptMan.Get('learning_window_end_frame', Int64(0))]),
        'Source excerpt range labeled separately from full learning window');
    end;
  finally
    LSeenMasters.Free;
    LSeenJobIds.Free;
    LLoudObj.Free;
  end;

  if Result.Valid then
    Result.Summary := Format('VERIFIED: %d/%d checks passed (0 failed)',
      [Result.PassedCount, Result.CheckCount])
  else
    Result.Summary := Format('FAILED: %d/%d checks passed (%d failed)',
      [Result.PassedCount, Result.CheckCount, Result.FailedCount]);
end;

function EncodeListeningManifestReportJSON(const ARep: TListeningManifestReport): TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.audition.listening_manifest_verify.v1');
  Result.Add('valid', ARep.Valid);
  Result.Add('check_count', ARep.CheckCount);
  Result.Add('passed_count', ARep.PassedCount);
  Result.Add('failed_count', ARep.FailedCount);
  Result.Add('summary', ARep.Summary);
  LArr := TJSONArray.Create;
  for I := 0 to High(ARep.Checks) do
    LArr.Add(TJSONObject.Create([
      'name', ARep.Checks[I].Name,
      'passed', ARep.Checks[I].Passed,
      'expected', ARep.Checks[I].Expected,
      'actual', ARep.Checks[I].Actual,
      'detail', ARep.Checks[I].Detail]));
  Result.Add('checks', LArr);
end;

function FormatListeningManifestReportText(const ARep: TListeningManifestReport): String;
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add('Listening Package Manifest Verification: ' + ARep.Summary);
    for I := 0 to High(ARep.Checks) do
      if not ARep.Checks[I].Passed then
        SL.Add(Format('  [FAIL] %s: expected=%s actual=%s (%s)',
          [ARep.Checks[I].Name, ARep.Checks[I].Expected, ARep.Checks[I].Actual, ARep.Checks[I].Detail]));
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

end.
